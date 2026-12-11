import Foundation
import NetGuardCore
import Network
import NetworkExtension
import os

// @unchecked: all mutable state is inside `lock`; `defaults` is thread-safe and `log` is immutable.
/// Shared mutable state of the filter: current snapshot + compiled decider, app liveness,
/// counters, per-flow cache and paused flows. Everything lives under one unfair lock.
final class FilterState: @unchecked Sendable {
    /// If `.pause()` turns out not to work for socket flows on device, flip this to `false`:
    /// `pauseForFreshCheck` then maps to `.drop()` (fail closed). Decided in Task 11.
    static let usePauseVerdict = true

    /// Paused flows older than this are resumed with `.drop()` (UDP is dropped by the OS at 10 s anyway).
    static let pauseTimeout: Duration = .seconds(5)
    /// `AppControl.checkNow` is requested at most this often while flows are paused.
    static let checkNowInterval: TimeInterval = 1
    static let flowCacheLimit = 10000
    /// A flow paused less than this long ago is never resumed: the system may not have received
    /// its `.pause()` verdict yet, and resuming a flow that is not paused is invalid.
    static let pauseResumeGrace: TimeInterval = 0.25

    private static let snapshotKey = "guardSnapshot"

    private struct Paused {
        let flow: NEFilterFlow
        let info: FlowInfo
        let addedAt: Date
    }

    private struct Inner {
        var snapshot: GuardSnapshot
        var decider: FlowDecider
        var appLastSeen: Date?
        var allowed = 0
        var dropped = 0
        // Per-flow cache for handleOutboundData, insertion-ordered for oldest-first eviction.
        var flowInfo: [UUID: FlowInfo] = [:]
        var flowOrder: [UUID] = []
        var pausedOrder = PausedFlows<UUID>()
        var paused: [UUID: Paused] = [:]
        var lastCheckRequest: Date?
        /// Snapshot ordering across connections; owner 0 at boot, so the first connection is accepted.
        var ordering = SnapshotOrdering()
    }

    private let lock: OSAllocatedUnfairLock<Inner>
    private let defaults: UserDefaults?
    private let log = Logger(subsystem: "io.github.evgenybaulin.GlassWork.filter", category: "filter")

    /// `appGroup` is nil only in a misconfigured build, which the provider refuses to start.
    init(appGroup: String?) {
        defaults = appGroup.flatMap { UserDefaults(suiteName: $0) }
        let stored = defaults?.data(forKey: Self.snapshotKey)
            .flatMap { try? JSONDecoder().decode(GuardSnapshot.self, from: $0) }
        let snapshot = stored ?? Self.bootDefault
        lock = OSAllocatedUnfairLock(uncheckedState: Inner(
            snapshot: snapshot,
            decider: FlowDecider(snapshot: snapshot)
        ))
        log
            .info(
                "boot: stored snapshot \(stored != nil, privacy: .public), revision \(snapshot.revision, privacy: .public)"
            )
    }

    /// Fail-closed stance used when nothing has been stored yet (fresh install, before onboarding):
    /// protection enabled, not currently blocked, `blockListed` with no rules, app-absent policy `.block`.
    /// With an empty rule list `blockListed` affects no flow, so this cannot break the network before the
    /// app pushes its first snapshot; once rules arrive, the 30 s app-absent rule applies as usual.
    static let bootDefault = GuardSnapshot(
        revision: 0, enabled: true, blocked: false, reason: nil, mode: .blockListed, rules: [],
        exemptHosts: [], lastGoodCheckAt: nil, freshnessSeconds: nil, appAbsentPolicy: .block
    )

    // MARK: Snapshot

    /// Result of applying a snapshot: paused flows to resume, each with its new decision.
    struct Resume {
        let flow: NEFilterFlow
        let decision: FlowDecision
    }

    /// Decodes and adopts `data` sent on the connection with accept sequence `connection`
    /// (see `SnapshotOrdering`). Returns nil — reply false, nothing adopted — on decode failure or when the
    /// sender is older than the connection that owns the current snapshot. A lower revision on the owner
    /// connection is acknowledged but ignored (returns `[]`).
    func apply(_ data: Data, connection: UInt64, now: Date = Date()) -> [Resume]? {
        guard let snapshot = try? JSONDecoder().decode(GuardSnapshot.self, from: data) else {
            log.error("apply: snapshot rejected (decode failed)")
            return nil
        }
        let decider = FlowDecider(snapshot: snapshot)
        let defaults = defaults
        let result: (verdict: SnapshotOrdering.Verdict, resumes: [Resume]) = lock.withLockUnchecked { inner in
            let verdict = inner.ordering.evaluate(revision: snapshot.revision, connection: connection)
            switch verdict {
            case .rejectOldConnection:
                return (verdict, [])
            case .ignoreStale:
                inner.appLastSeen = now // still an authenticated message from the current app
                return (verdict, [])
            case .adopt:
                inner.appLastSeen = now
                inner.snapshot = snapshot
                inner.decider = decider
                // Persisted under the lock so storage order matches adoption order.
                defaults?.set(data, forKey: Self.snapshotKey)
                return (verdict, Self.redecidePaused(&inner, now: now))
            }
        }
        switch result.verdict {
        case .adopt:
            log
                .info(
                    "apply: revision \(snapshot.revision, privacy: .public), resumed \(result.resumes.count, privacy: .public)"
                )
            return result.resumes
        case .ignoreStale:
            log.info("apply: stale revision \(snapshot.revision, privacy: .public) ignored")
            return []
        case .rejectOldConnection:
            log.error("apply: rejected from superseded connection")
            return nil
        }
    }

    var revision: Int {
        lock.withLockUnchecked { $0.snapshot.revision }
    }

    func heartbeat(now: Date = Date()) {
        lock.withLockUnchecked { $0.appLastSeen = now }
    }

    var stats: (allowed: Int, dropped: Int) {
        lock.withLockUnchecked { ($0.allowed, $0.dropped) }
    }

    // MARK: Flows

    /// Decides a new flow. Pause bookkeeping happens here, under the lock, before the verdict is returned.
    /// `requestCheck` is true when the caller should ask the app for a fresh check now.
    func decideNew(_ flow: NEFilterFlow, info: FlowInfo, now: Date = Date())
        -> (decision: FlowDecision, requestCheck: Bool)
    {
        lock.withLockUnchecked { inner in
            var decision = inner.decider.decide(info, now: now, appLastSeen: inner.appLastSeen)
            if decision == .pauseForFreshCheck, !Self.usePauseVerdict {
                decision = .drop
            }
            var requestCheck = false
            switch decision {
            case .pauseForFreshCheck:
                inner.pausedOrder.add(flow.identifier, at: now)
                inner.paused[flow.identifier] = Paused(flow: flow, info: info, addedAt: now)
                requestCheck = Self.takeCheckSlot(&inner, now: now)
            case .inspect:
                Self.cache(flow.identifier, info, &inner)
                Self.count(decision, &inner)
            case .allow, .drop:
                Self.count(decision, &inner)
            }
            return (decision, requestCheck)
        }
    }

    /// For a cached (inspected) flow: whether to drop its outbound data now.
    func shouldDropOutbound(_ id: UUID, fallback: () -> FlowInfo, now: Date = Date()) -> Bool {
        lock.withLockUnchecked { inner in
            let info: FlowInfo
            if let cached = inner.flowInfo[id] {
                info = cached
            } else {
                info = fallback()
                Self.cache(id, info, &inner)
            }
            let drop = inner.decider.shouldDropOutbound(info, now: now, appLastSeen: inner.appLastSeen)
            if drop {
                inner.dropped += 1
            }
            return drop
        }
    }

    /// Drops the cached info. The id stays in `flowOrder` until evicted (keeps this O(1)); the order
    /// list is bounded by `flowCacheLimit` either way.
    func forget(_ id: UUID) {
        lock.withLockUnchecked { _ = $0.flowInfo.removeValue(forKey: id) }
    }

    /// Timer tick: paused flows past the timeout are returned for `.drop()`; the rest (older than the
    /// grace period) are re-decided against the current decider, and those no longer pausing are returned
    /// for resumption. Also says whether to re-request a check.
    struct Tick {
        let expired: [NEFilterFlow]
        let resumes: [Resume]
        let requestCheck: Bool
    }

    func tick(now: Date = Date()) -> Tick {
        lock.withLockUnchecked { inner in
            var flows: [NEFilterFlow] = []
            for id in inner.pausedOrder.expired(now: now, timeout: Self.pauseTimeout) {
                if let paused = inner.paused.removeValue(forKey: id) {
                    flows.append(paused.flow)
                }
            }
            inner.dropped += flows.count
            let resumes = Self.redecidePaused(&inner, now: now)
            let requestCheck = !inner.paused.isEmpty && Self.takeCheckSlot(&inner, now: now)
            return Tick(expired: flows, resumes: resumes, requestCheck: requestCheck)
        }
    }

    /// FlowInfo from a flow: host = `remoteHostname ?? url.host`, endpoint from `remoteFlowEndpoint`.
    static func info(of flow: NEFilterFlow) -> FlowInfo {
        guard let socket = flow as? NEFilterSocketFlow else {
            return FlowInfo(host: flow.url?.host, remoteIP: nil, remotePort: 0)
        }
        let host = socket.remoteHostname ?? flow.url?.host
        guard let endpoint = socket.remoteFlowEndpoint, case let .hostPort(endpointHost, port) = endpoint else {
            // Unconnected UDP: no endpoint yet.
            return FlowInfo(host: host, remoteIP: nil, remotePort: 0)
        }
        let address: String? = switch endpointHost {
        case let .ipv4(ipv4): "\(ipv4)"
        case let .ipv6(ipv6): "\(ipv6)"
        case let .name(name, _): (IPv4Address(name) != nil || IPv6Address(name) != nil) ? name : nil
        @unknown default: nil
        }
        return FlowInfo(host: host, remoteIP: address, remotePort: Int(port.rawValue))
    }

    // MARK: Private (call with the lock held)

    /// Re-decides paused flows older than the grace period. Those still pausing are re-added with their
    /// original time (the expiry clock keeps running); the rest are returned for resumption.
    private static func redecidePaused(_ inner: inout Inner, now: Date) -> [Resume] {
        var out: [Resume] = []
        for id in inner.pausedOrder.drain(olderThan: pauseResumeGrace, now: now) {
            guard let paused = inner.paused[id] else { continue }
            let decision = inner.decider.decide(paused.info, now: now, appLastSeen: inner.appLastSeen)
            if decision == .pauseForFreshCheck {
                inner.pausedOrder.add(id, at: paused.addedAt)
            } else {
                inner.paused.removeValue(forKey: id)
                if decision == .inspect {
                    cache(id, paused.info, &inner)
                }
                count(decision, &inner)
                out.append(Resume(flow: paused.flow, decision: decision))
            }
        }
        return out
    }

    private static func takeCheckSlot(_ inner: inout Inner, now: Date) -> Bool {
        if let last = inner.lastCheckRequest, now.timeIntervalSince(last) >= 0,
           now.timeIntervalSince(last) < checkNowInterval
        {
            return false
        }
        inner.lastCheckRequest = now
        return true
    }

    private static func cache(_ id: UUID, _ info: FlowInfo, _ inner: inout Inner) {
        if inner.flowInfo.updateValue(info, forKey: id) == nil {
            inner.flowOrder.append(id)
        }
        if inner.flowOrder.count > flowCacheLimit {
            let excess = inner.flowOrder.count - flowCacheLimit
            for old in inner.flowOrder.prefix(excess) {
                inner.flowInfo.removeValue(forKey: old)
            }
            inner.flowOrder.removeFirst(excess)
        }
    }

    private static func count(_ decision: FlowDecision, _ inner: inout Inner) {
        switch decision {
        case .allow, .inspect: inner.allowed += 1
        case .drop: inner.dropped += 1
        case .pauseForFreshCheck: break
        }
    }
}
