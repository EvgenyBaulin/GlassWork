import Foundation

public struct FlowInfo: Sendable {
    public var host: String?
    public var remoteIP: String?
    public var remotePort: Int

    public init(host: String?, remoteIP: String?, remotePort: Int) {
        self.host = host
        self.remoteIP = remoteIP
        self.remotePort = remotePort
    }
}

public enum FlowDecision: Equatable, Sendable {
    case allow, drop
    /// Let the flow through but keep inspecting outbound data (spec 7.3).
    case inspect
    case pauseForFreshCheck
}

/// Pure per-flow decision logic. Rules are compiled once in `init`.
public struct FlowDecider: Sendable {
    public static let appAbsentAfter: TimeInterval = 30

    private let snapshot: GuardSnapshot
    private let rules: RuleSet
    private let exempt: Set<String>

    public init(snapshot: GuardSnapshot) {
        self.snapshot = snapshot
        rules = RuleSet.parse(snapshot.rules.joined(separator: "\n")).rules
        exempt = Set(snapshot.exemptHosts.compactMap { HostNormalizer.normalize($0) })
    }

    public func decide(_ flow: FlowInfo, now: Date, appLastSeen: Date?) -> FlowDecision {
        guard snapshot.enabled, isAffected(flow) else { return .allow }
        if effectivelyBlocked(now: now, appLastSeen: appLastSeen) {
            return .drop
        }
        if let fresh = snapshot.freshnessSeconds {
            if let good = snapshot.lastGoodCheckAt {
                // A check timestamp in the future (clock skew/rollback) is not trusted: treat as stale.
                let age = now.timeIntervalSince(good)
                if age < 0 || age > TimeInterval(fresh) {
                    return .pauseForFreshCheck
                }
            } else {
                return .pauseForFreshCheck
            }
        }
        return .inspect
    }

    public func shouldDropOutbound(_ flow: FlowInfo, now: Date, appLastSeen: Date?) -> Bool {
        guard snapshot.enabled, isAffected(flow) else { return false }
        return effectivelyBlocked(now: now, appLastSeen: appLastSeen)
    }

    /// Not exempt and affected by the current mode.
    private func isAffected(_ flow: FlowInfo) -> Bool {
        if flow.remotePort == 53 {
            return false
        }
        if let address = flow.remoteIP {
            if AddressExemptions.isExempt(address: address) {
                return false
            }
        } else {
            // Unconnected UDP with no endpoint and no host yet: carries no named host, so it cannot be
            // a listed-host leak; allowing it keeps mDNS/DNS-over-sendto working.
            if flow.host == nil, flow.remotePort == 0 {
                return false
            }
            // No endpoint, but the host may itself be an IP literal.
            if let host = flow.host, AddressExemptions.isExempt(address: host) {
                return false
            }
        }
        var listed = false
        if let host = flow.host, let normalizedHost = HostNormalizer.normalize(host) {
            if exempt.contains(normalizedHost) {
                return false
            }
            listed = rules.match(normalizedHost) != nil
        }
        return snapshot.mode == .blockListed ? listed : !listed
    }

    private func effectivelyBlocked(now: Date, appLastSeen: Date?) -> Bool {
        if snapshot.blocked {
            return true
        }
        guard snapshot.appAbsentPolicy == .block else { return false }
        guard let seen = appLastSeen else { return true }
        // A last-seen time in the future (clock skew/rollback) is not trusted: treat the app as absent.
        let age = now.timeIntervalSince(seen)
        return age < 0 || age > Self.appAbsentAfter
    }
}
