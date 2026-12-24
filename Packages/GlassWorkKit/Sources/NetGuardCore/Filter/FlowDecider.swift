import Foundation
import Network

public enum FlowTransport: Sendable { case tcp, udp, other }

/// The verified signing identity of the process that opened a flow.
public enum FlowSource: Equatable, Sendable {
    /// GlassWork itself (team and identifier checked).
    case thisApp
    /// The system DNS resolver, `com.apple.mDNSResponder` (Apple-signed).
    case systemResolver
    /// Anything else, or an identity that could not be verified.
    case other
}

public struct FlowInfo: Equatable, Sendable {
    public var host: String?
    public var remoteIP: String?
    public var remotePort: Int
    public var transport: FlowTransport
    /// The flow was initiated by the remote side (a connection accepted by a local server).
    public var inbound: Bool
    /// Verified source identity, or nil until it is needed (resolving it costs a code-signing check).
    public var source: FlowSource?
    /// False while the name may still be read from the flow's first outbound bytes.
    public var nameFinal: Bool
    /// The flow's first bytes are an HTTP request whose destination cannot be pinned down; these are the
    /// names it shows (empty when one is not valid).
    public var ambiguousNames: [String]?

    public init(
        host: String?,
        remoteIP: String?,
        remotePort: Int,
        transport: FlowTransport = .tcp,
        inbound: Bool = false,
        source: FlowSource? = nil,
        nameFinal: Bool = true
    ) {
        self.host = host
        self.remoteIP = remoteIP
        self.remotePort = remotePort
        self.transport = transport
        self.inbound = inbound
        self.source = source
        self.nameFinal = nameFinal
    }

    /// No remote endpoint (UDP `sendto` on an unconnected socket): each datagram may go elsewhere.
    public var unconnected: Bool {
        remoteIP == nil && remotePort == 0
    }

    var hasName: Bool {
        guard let host else { return false }
        return !host.isEmpty
    }
}

/// How the current rules see a flow; depends only on the snapshot and the flow, not on time.
public enum FlowClass: Equatable, Sendable {
    /// Never affected (exempt address, system DNS, this app's country check): final allow.
    case exempt
    /// Not affected by the mode now; passes, but stays inspectable so a later change can catch it.
    case unaffected
    /// Paused while blocked or stale.
    case affected
    /// Outbound TCP without a name: decided once the name is read from its first bytes.
    case awaitingName
}

public enum FlowDecision: Equatable, Sendable {
    /// Final: the system stops showing the flow to the filter.
    case allow
    case drop
    /// Let the data through but keep seeing it, so the flow can still be dropped later.
    case inspect
    case pauseForFreshCheck
}

/// What to do with a chunk of data of an inspected flow.
public enum DataDecision: Equatable, Sendable { case pass, drop, pause }

/// Pure per-flow decision logic. Rules are compiled once in `init`; the value is immutable, so it can be
/// copied out of a lock and evaluated without holding it.
public struct FlowDecider: Sendable {
    /// The app sends a heartbeat every 2 s; three missed ones mean it is gone.
    public static let appAbsentAfter: TimeInterval = 6

    public let snapshot: GuardSnapshot
    /// A temporary pause of the snapshot is in force (see `startPause`): nothing is affected.
    public private(set) var suspended = false
    private let rules: RuleSet
    private let exempt: Set<String>
    private let resolvers: Set<Data>

    public init(snapshot: GuardSnapshot) {
        self.init(
            snapshot: snapshot,
            rules: RuleSet.parse(snapshot.rules.joined(separator: "\n")).rules,
            exempt: Set(snapshot.exemptHosts.compactMap { HostNormalizer.normalize($0) }),
            resolvers: Set(snapshot.dnsResolvers.compactMap(Self.addressBytes))
        )
    }

    private init(snapshot: GuardSnapshot, rules: RuleSet, exempt: Set<String>, resolvers: Set<Data>) {
        self.snapshot = snapshot
        self.rules = rules
        self.exempt = exempt
        self.resolvers = resolvers
    }

    /// Takes the compiled rules of `current` when `snapshot` classifies flows the same way (only the
    /// time-dependent fields changed), so a routine snapshot does not recompile large rule sets.
    public init(snapshot: GuardSnapshot, reusing current: FlowDecider) {
        guard FilterCore.classifiesAlike(current.snapshot, snapshot) else {
            self.init(snapshot: snapshot)
            return
        }
        self.init(snapshot: snapshot, rules: current.rules, exempt: current.exempt, resolvers: current.resolvers)
    }

    // MARK: Pause

    /// Starts the snapshot's pause when its end lies ahead; a missing or past end means not paused.
    mutating func startPause(now: Date) {
        suspended = snapshot.pausedUntil.map { $0 > now } ?? false
    }

    /// Ends a pause whose time has come. A pause never starts again once ended. Returns true when it ended.
    mutating func endPause(now: Date) -> Bool {
        guard suspended, snapshot.pausedUntil.map({ $0 <= now }) ?? true else { return false }
        suspended = false
        return true
    }

    private var isEnabled: Bool {
        snapshot.enabled && !suspended
    }

    // MARK: Classification

    /// `resolveSource` is called only when the identity can change the answer (the flow would otherwise
    /// be affected), and only when `flow.source` is nil.
    public func classify(_ flow: FlowInfo, resolveSource: () -> FlowSource = { .other }) -> FlowClass {
        if let address = flow.remoteIP {
            if AddressExemptions.isExempt(address: address) {
                return .exempt
            }
        } else if let host = flow.host, AddressExemptions.isExempt(address: host) {
            return .exempt
        }
        if flow.remotePort == 53, let address = flow.remoteIP, let bytes = Self.addressBytes(address),
           resolvers.contains(bytes)
        {
            return .exempt
        }
        let base = baseClass(flow)
        guard base == .affected || base == .awaitingName else { return base }
        switch flow.source ?? resolveSource() {
        case .systemResolver where isPlainDNS(flow):
            return .exempt
        case .thisApp where isCountryCheck(flow):
            return .exempt
        case .systemResolver, .thisApp, .other:
            return base
        }
    }

    /// DNS over TCP or UDP port 53. The system resolver's other traffic (DNS over HTTPS or TLS) follows
    /// the rules like any other flow.
    private func isPlainDNS(_ flow: FlowInfo) -> Bool {
        flow.remotePort == 53 && (flow.transport == .tcp || flow.transport == .udp)
    }

    private func baseClass(_ flow: FlowInfo) -> FlowClass {
        guard isEnabled else { return .unaffected }
        if let names = flow.ambiguousNames {
            // Possibly going to any of the names: never listed in allow-only mode; in block-listed mode
            // unaffected only when every name is known and none is listed.
            guard snapshot.mode == .blockListed, !names.isEmpty else { return .affected }
            return names.contains { rules.match($0) != nil } ? .affected : .unaffected
        }
        guard flow.hasName, let host = flow.host else {
            if !flow.nameFinal, flow.transport == .tcp, !flow.inbound {
                return .awaitingName
            }
            // A name that cannot be determined is "not listed": paused in allow-only mode. In block-listed
            // mode it cannot be matched, except QUIC (UDP 443), whose name is not read here.
            if snapshot.mode == .allowOnlyListed {
                return .affected
            }
            return flow.transport == .udp && flow.remotePort == 443 ? .affected : .unaffected
        }
        let listed = rules.match(host) != nil
        return listed == (snapshot.mode == .blockListed) ? .affected : .unaffected
    }

    /// The country-check hosts are exempt only for this app's own HTTPS requests.
    private func isCountryCheck(_ flow: FlowInfo) -> Bool {
        guard flow.transport == .tcp, flow.remotePort == 443, !flow.inbound, let host = flow.host,
              let name = HostNormalizer.normalize(host)
        else { return false }
        return exempt.contains(name)
    }

    /// The flow has no name the rules could match, in block-listed mode (shown to the user as a count).
    public func isUndeterminedName(_ flow: FlowInfo, class flowClass: FlowClass) -> Bool {
        isEnabled && snapshot.mode == .blockListed && !flow.inbound && !flow.hasName
            && flow.ambiguousNames == nil
            && (flowClass == .affected || flowClass == .unaffected)
    }

    // MARK: Decisions

    public func decide(
        _ flow: FlowInfo,
        now: Date,
        appLastSeen: Date?,
        pathChangedAt: Date? = nil,
        resolveSource: () -> FlowSource = { .other }
    ) -> FlowDecision {
        decision(
            for: classify(flow, resolveSource: resolveSource),
            unconnected: flow.unconnected,
            now: now,
            appLastSeen: appLastSeen,
            pathChangedAt: pathChangedAt
        )
    }

    /// Verdict for a new flow (or a paused new flow being re-decided). An unconnected UDP flow is only
    /// inspected: each datagram is judged by its own destination.
    public func decision(
        for flowClass: FlowClass,
        unconnected: Bool = false,
        now: Date,
        appLastSeen: Date?,
        pathChangedAt: Date?
    ) -> FlowDecision {
        if unconnected, flowClass != .exempt {
            return .inspect
        }
        switch flowClass {
        case .exempt:
            return .allow
        case .unaffected, .awaitingName:
            return .inspect
        case .affected:
            if effectivelyBlocked(now: now, appLastSeen: appLastSeen) {
                return .drop
            }
            if pathStale(pathChangedAt) || freshnessStale(now: now) {
                return .pauseForFreshCheck
            }
            return .inspect
        }
    }

    /// Verdict for data of a flow that is being inspected. A network change not yet confirmed by a good
    /// check pauses existing affected flows too. `firstAuthorization` marks the first data of a flow whose
    /// class became known only now (its name came from its first bytes, or an unconnected socket's
    /// datagram shows a new destination): the new-flow freshness rule applies to it.
    public func dataDecision(
        for flowClass: FlowClass,
        now: Date,
        appLastSeen: Date?,
        pathChangedAt: Date?,
        firstAuthorization: Bool = false
    ) -> DataDecision {
        guard flowClass == .affected else { return .pass }
        if effectivelyBlocked(now: now, appLastSeen: appLastSeen) {
            return .drop
        }
        if pathStale(pathChangedAt) || (firstAuthorization && freshnessStale(now: now)) {
            return .pause
        }
        return .pass
    }

    /// Traffic is paused in allow-only mode: every flow that is not exempt must go, including open ones to
    /// listed hosts (a reused connection can carry requests for other sites).
    public func strictPause(now: Date, appLastSeen: Date?) -> Bool {
        isEnabled && snapshot.mode == .allowOnlyListed && effectivelyBlocked(now: now, appLastSeen: appLastSeen)
    }

    public func effectivelyBlocked(now: Date, appLastSeen: Date?) -> Bool {
        if suspended {
            return false
        }
        if snapshot.blocked {
            return true
        }
        guard snapshot.appAbsentPolicy == .block else { return false }
        guard let seen = appLastSeen else { return true }
        // A last-seen time in the future (clock skew/rollback) is not trusted: treat the app as absent.
        let age = now.timeIntervalSince(seen)
        return age < 0 || age > Self.appAbsentAfter
    }

    /// The network changed after the last good check (or there was none): not confirmed yet.
    func pathStale(_ pathChangedAt: Date?) -> Bool {
        guard let changed = pathChangedAt else { return false }
        guard let good = snapshot.lastGoodCheckAt else { return true }
        return good <= changed
    }

    private func freshnessStale(now: Date) -> Bool {
        guard let fresh = snapshot.freshnessSeconds else { return false }
        guard let good = snapshot.lastGoodCheckAt else { return true }
        // A check timestamp in the future (clock skew/rollback) is not trusted: treat as stale.
        let age = now.timeIntervalSince(good)
        return age < 0 || age > TimeInterval(fresh)
    }

    /// Raw address bytes (IPv4-mapped IPv6 as IPv4), so textual forms of one address compare equal.
    static func addressBytes(_ text: String) -> Data? {
        var address = Substring(text)
        if let percent = address.firstIndex(of: "%") {
            address = address[..<percent]
        }
        let plain = String(address)
        if let ipv4 = IPv4Address(plain) {
            return ipv4.rawValue
        }
        guard let ipv6 = IPv6Address(plain) else { return nil }
        let bytes = ipv6.rawValue
        if bytes.prefix(10).allSatisfy({ $0 == 0 }), bytes[bytes.startIndex + 10] == 0xFF,
           bytes[bytes.startIndex + 11] == 0xFF
        {
            return Data(bytes.suffix(4))
        }
        return bytes
    }
}
