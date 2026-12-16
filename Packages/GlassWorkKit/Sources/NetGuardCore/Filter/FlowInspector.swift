import Foundation

/// What the filter remembers about a flow it keeps inspecting.
public struct TrackedFlow: Equatable, Sendable {
    public var info: FlowInfo
    public var flowClass: FlowClass
    /// `FilterCore.generation` the class was computed for.
    public var generation: UInt64
    /// Already counted as a flow whose name could not be determined.
    public var countedUndetermined = false
    /// Unconnected UDP: each datagram is judged by the destination it shows at that moment.
    public let followsEndpoint: Bool
    /// The name was read from the flow's own bytes: it cannot be learned again from the flow later.
    public var nameFromBytes = false
    /// The class became known after the flow started (its name was still to be read): its first data
    /// is held to the new-flow rules, freshness included.
    public var authorizationPending: Bool
    /// Outbound bytes held while the name is read (at most `ServerNameSniffer.maxBytes`).
    public var prefix = Data()

    public init(info: FlowInfo, flowClass: FlowClass, generation: UInt64) {
        self.info = info
        self.flowClass = flowClass
        self.generation = generation
        followsEndpoint = info.unconnected
        authorizationPending = !info.nameFinal
    }

    /// Whether the next data is a first authorization (see `FlowDecider.dataDecision`).
    public var firstAuthorization: Bool {
        authorizationPending || followsEndpoint
    }
}

/// Brings a tracked flow's class up to date before a chunk of its data is judged: learns the name from
/// the first outbound bytes, follows the destination of unconnected UDP, and re-classifies after a rules
/// change. Pure, so the filter can run it outside its lock.
public enum FlowInspector {
    public enum Step: Equatable, Sendable {
        /// The class is current; judge the data with `FlowDecider.dataDecision`.
        case ready
        /// Hold the data and ask to be shown this many bytes from the start of this chunk.
        case waitForBytes(Int)
    }

    /// What arrived. `outbound` carries outbound bytes and their offset from the start of the flow, nil for
    /// inbound data. `refreshed` is the flow's current endpoint, passed for unconnected UDP whose
    /// destination changes per datagram. `end` marks the end of the outbound data (no more bytes will come).
    public struct Chunk {
        public var outbound: (bytes: Data, offset: Int)?
        public var refreshed: FlowInfo?
        public var end: Bool

        public init(outbound: (bytes: Data, offset: Int)?, refreshed: FlowInfo? = nil, end: Bool = false) {
            self.outbound = outbound
            self.refreshed = refreshed
            self.end = end
        }
    }

    public static func prepare(
        _ entry: inout TrackedFlow,
        _ chunk: Chunk,
        decider: FlowDecider,
        generation: UInt64,
        resolveSource: () -> FlowSource
    ) -> Step {
        var reclassify = entry.generation != generation
        if entry.followsEndpoint, let refreshed = chunk.refreshed {
            entry.info.remoteIP = refreshed.remoteIP
            entry.info.remotePort = refreshed.remotePort
            if entry.info.host == nil {
                entry.info.host = refreshed.host
            }
            reclassify = true
        }
        if !entry.info.nameFinal {
            if chunk.end {
                // No more bytes: whatever the held prefix says is final. A name cut off mid-way could have
                // been a listed one, so it is never taken as no name.
                let result = ServerNameSniffer.sniff(entry.prefix)
                if case .needMore = result {
                    markIncomplete(&entry)
                } else {
                    learn(result, &entry)
                }
                settleName(&entry)
                reclassify = true
            } else if let outbound = chunk.outbound {
                if let wait = readName(&entry, outbound: outbound) {
                    return wait
                }
                reclassify = true
            } else {
                // Inbound data before the name is known (a server that speaks first): judge this chunk
                // as a flow without a name; `nameFinal` stays false, so outbound bytes are still read.
                var unnamed = entry.info
                unnamed.nameFinal = true
                entry.flowClass = decider.classify(unnamed, resolveSource: resolveSource)
                entry.generation = generation
                return .ready
            }
        }
        if reclassify {
            entry.flowClass = decider.classify(entry.info, resolveSource: resolveSource)
            entry.generation = generation
        }
        return .ready
    }

    /// Adds the chunk to the held prefix and reads the name. The system may show the held bytes again
    /// from offset 0 or only the bytes after them; both are handled. A gap (bytes that were never shown)
    /// ends the attempt: the name, if one had started, is incomplete. Returns a wait step while more bytes
    /// are needed.
    private static func readName(_ entry: inout TrackedFlow, outbound: (bytes: Data, offset: Int)) -> Step? {
        let held = entry.prefix.count
        let end = outbound.offset + outbound.bytes.count
        if outbound.offset > held {
            markIncomplete(&entry)
            settleName(&entry)
            return nil
        }
        if end > held {
            entry.prefix.append(outbound.bytes.suffix(end - held))
        }
        let result = ServerNameSniffer.sniff(entry.prefix)
        if case let .needMore(count) = result, count <= ServerNameSniffer.maxBytes {
            return .waitForBytes(max(outbound.bytes.count + 1, count - outbound.offset))
        }
        learn(result, &entry)
        settleName(&entry)
        return nil
    }

    /// Bytes of a name were held but it never completed: possibly any name (affected in both modes).
    private static func markIncomplete(_ entry: inout TrackedFlow) {
        guard !entry.prefix.isEmpty else { return }
        entry.info.ambiguousNames = []
        entry.nameFromBytes = true
    }

    /// Takes the name, or the candidate names of an ambiguous request, from what the sniffer read.
    private static func learn(_ result: ServerNameSniffer.Result, _ entry: inout TrackedFlow) {
        switch result {
        case let .name(name):
            entry.info.host = name
        case let .ambiguous(names):
            entry.info.ambiguousNames = names
        case .needMore, .none:
            return
        }
        entry.nameFromBytes = true
    }

    private static func settleName(_ entry: inout TrackedFlow) {
        entry.info.nameFinal = true
        entry.prefix = Data()
    }
}
