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

    public init(info: FlowInfo, flowClass: FlowClass, generation: UInt64) {
        self.info = info
        self.flowClass = flowClass
        self.generation = generation
        followsEndpoint = info.unconnected
    }
}

/// Brings a tracked flow's class up to date before a chunk of its data is judged: learns the name from
/// the first outbound bytes, follows the destination of unconnected UDP, and re-classifies after a rules
/// change. Pure, so the filter can run it outside its lock.
public enum FlowInspector {
    public enum Step: Equatable, Sendable {
        /// The class is current; judge the data with `FlowDecider.dataDecision`.
        case ready
        /// Hold the data: show the filter at least this many bytes from the start of the flow.
        case waitForBytes(Int)
    }

    /// What arrived: `outbound` carries the bytes and their offset for outbound data, nil for inbound
    /// data. `refreshed` is the flow's current endpoint info, passed for unconnected UDP whose destination
    /// changes per datagram.
    public struct Chunk {
        public var outbound: (bytes: Data, offset: Int)?
        public var refreshed: FlowInfo?

        public init(outbound: (bytes: Data, offset: Int)?, refreshed: FlowInfo? = nil) {
            self.outbound = outbound
            self.refreshed = refreshed
        }
    }

    /// Returns the step and whether the flow should now be counted as having no determinable name.
    public static func prepare(
        _ entry: inout TrackedFlow,
        _ chunk: Chunk,
        decider: FlowDecider,
        generation: UInt64,
        resolveSource: () -> FlowSource
    ) -> (step: Step, countUndetermined: Bool) {
        let outbound = chunk.outbound, refreshed = chunk.refreshed
        var reclassify = entry.generation != generation
        if entry.followsEndpoint, let refreshed {
            entry.info.remoteIP = refreshed.remoteIP
            entry.info.remotePort = refreshed.remotePort
            if entry.info.host == nil {
                entry.info.host = refreshed.host
            }
            reclassify = true
        }
        if entry.flowClass == .awaitingName || !entry.info.nameFinal {
            if let outbound {
                if outbound.offset == 0 {
                    switch ServerNameSniffer.sniff(outbound.bytes) {
                    case let .name(name):
                        entry.info.host = name
                    case let .needMore(count) where count <= ServerNameSniffer.maxBytes:
                        return (.waitForBytes(count), false)
                    case .needMore, .none:
                        break
                    }
                }
                entry.info.nameFinal = true
                reclassify = true
            } else {
                // Inbound data before the name is known (a server that speaks first): judge this chunk
                // as a flow without a name; `nameFinal` stays false, so outbound bytes are still read.
                var unnamed = entry.info
                unnamed.nameFinal = true
                entry.flowClass = decider.classify(unnamed, resolveSource: resolveSource)
                entry.generation = generation
                return (.ready, false)
            }
        }
        if reclassify {
            entry.flowClass = decider.classify(entry.info, resolveSource: resolveSource)
            entry.generation = generation
        }
        var count = false
        if !entry.countedUndetermined, entry.info.nameFinal,
           decider.isUndeterminedName(entry.info, class: entry.flowClass)
        {
            entry.countedUndetermined = true
            count = true
        }
        return (.ready, count)
    }
}
