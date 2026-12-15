import Foundation
import NetGuardCore
import Network
import NetworkExtension
import os

// @unchecked: all mutable state is inside `lock`; `defaults`, `identity` and `log` are thread-safe or immutable.
/// Shared mutable state of the filter: the policy (`FilterCore`), the flows it keeps inspecting, paused
/// flows and counters, under one unfair lock. Rules are evaluated outside the lock on an immutable copy of
/// the decider; the lock only guards bookkeeping.
final class FilterState: @unchecked Sendable {
    /// If `.pause()` turns out not to work for socket flows on device, flip this to `false`:
    /// `pauseForFreshCheck` then maps to `.drop()` (fail closed).
    static let usePauseVerdict = true

    /// Paused flows older than this are resumed with `.drop()` (UDP is dropped by the OS at 10 s anyway).
    static let pauseTimeout: Duration = .seconds(5)
    /// `AppControl.checkNow` is requested at most this often while flows are paused.
    static let checkNowInterval: TimeInterval = 1
    /// Inspected flows remembered at once; the oldest are forgotten first (and re-read from the flow).
    static let flowCacheLimit = 10000
    /// A flow paused less than this long ago is never resumed: the system may not have received
    /// its `.pause()` verdict yet, and resuming a flow that is not paused is invalid.
    static let pauseResumeGrace: TimeInterval = 0.25

    private static let snapshotKey = "guardSnapshot"
    private static let configuredKey = "guardConfigured"

    enum PauseKind {
        case newFlow
        /// A data callback was paused; resuming passes `passBytes` of that chunk.
        case data(passBytes: Int)
    }

    /// What to do with a chunk of data.
    enum DataAction: Equatable {
        case pass(Int)
        /// Hold everything and show at least this many bytes from the start.
        case wait(Int)
        case drop
        case pause
    }

    enum CompleteAction { case allow, drop, keepInspecting }

    struct Resume {
        let flow: NEFilterFlow
        let kind: PauseKind
        /// For `.newFlow`.
        let decision: FlowDecision
        /// For `.data`.
        let dataDecision: DataDecision
    }

    /// Side effects of a state change for the provider to carry out after the lock is released.
    struct Effects {
        var resumes: [Resume] = []
        /// Inspected flows that are affected and must stop now.
        var drops: [NEFilterSocketFlow] = []
        var expired: [(flow: NEFilterFlow, kind: PauseKind)] = []
        var requestCheck = false
    }

    private struct Paused {
        let flow: NEFilterFlow
        let token: Data?
        var entry: TrackedFlow
        let kind: PauseKind
        let addedAt: Date
    }

    private struct Tracked {
        let flow: NEFilterSocketFlow?
        let token: Data?
        var entry: TrackedFlow
        var outboundDone = false
        var inboundDone = false
    }

    private struct Inner {
        var core: FilterCore
        var allowed = 0
        var dropped = 0
        var undetermined = 0
        var flows: [UUID: Tracked] = [:]
        var flowOrder: [UUID] = []
        var orderHead = 0
        var pausedOrder = PausedFlows<UUID>()
        var paused: [UUID: Paused] = [:]
        var lastCheckRequest: Date?
        /// Effective block state at the last sweep, to notice the app going absent.
        var sweptBlocked = false
    }

    private let lock: OSAllocatedUnfairLock<Inner>
    private let defaults: UserDefaults?
    private let identity: SourceIdentity
    private let log = Logger(subsystem: "io.github.evgenybaulin.GlassWork.filter", category: "filter")

    /// `appGroup` is nil only in a misconfigured build, which the provider refuses to start.
    init(appGroup: String?, identity: SourceIdentity) {
        defaults = appGroup.flatMap { UserDefaults(suiteName: $0) }
        self.identity = identity
        let stored = defaults?.data(forKey: Self.snapshotKey)
        let configured = defaults?.object(forKey: Self.configuredKey) as? Bool
        let core = FilterCore(stored: stored, configured: configured)
        lock = OSAllocatedUnfairLock(uncheckedState: Inner(core: core))
        log.info(
            "boot: \(String(describing: core.boot), privacy: .public), revision \(core.snapshot.revision, privacy: .public)"
        )
    }

    // MARK: App messages

    /// Decodes (outside the lock) and adopts `data` from the connection with accept sequence `connection`.
    /// Returns whether it was accepted, and the flows to resume or drop under the new state.
    func apply(_ data: Data, connection: UInt64, now: Date = Date()) -> (accepted: Bool, effects: Effects) {
        let current = lock.withLockUnchecked { $0.core.decider }
        let prepared = FilterCore.prepare(data, current: current)
        let defaults = defaults
        let result = lock.withLockUnchecked { inner -> FilterCore.ApplyResult in
            let (result, persist) = inner.core.apply(prepared, data: data, connection: connection, now: now)
            // Persisted under the lock so storage order matches adoption order.
            switch persist {
            case let .store(data, configured):
                defaults?.set(data, forKey: Self.snapshotKey)
                defaults?.set(configured, forKey: Self.configuredKey)
            case .clearSnapshot:
                defaults?.removeObject(forKey: Self.snapshotKey)
                defaults?.set(true, forKey: Self.configuredKey)
            case nil:
                break
            }
            return result
        }
        let revision = lock.withLockUnchecked { $0.core.snapshot.revision }
        switch result {
        case .adopted:
            log.info("apply: revision \(revision, privacy: .public)")
            return (true, stateChanged(now: now))
        case .ignoredStale:
            return (true, Effects())
        case .rejectedOldConnection:
            log.error("apply: rejected from superseded connection")
            return (false, Effects())
        case .undecodable:
            log.error("apply: snapshot could not be read, everything not exempt is paused")
            return (false, stateChanged(now: now))
        }
    }

    func heartbeat(connection: UInt64, now: Date = Date()) {
        lock.withLockUnchecked { _ = $0.core.heartbeat(connection: connection, now: now) }
    }

    func appLeaving(connection: UInt64, now: Date = Date()) -> Effects {
        let left = lock.withLockUnchecked { $0.core.appLeaving(connection: connection) }
        guard left else { return Effects() }
        log.info("app: leaving")
        return stateChanged(now: now)
    }

    func pathUpdate(_ signature: PathSignature, now: Date = Date()) -> Effects {
        let changed = lock.withLockUnchecked { $0.core.pathUpdate(signature, now: now) }
        guard changed else { return Effects() }
        log.info("path: changed, affected flows wait for a newer good check")
        var effects = stateChanged(now: now)
        effects.requestCheck = lock.withLockUnchecked { Self.takeCheckSlot(&$0, now: now) }
        return effects
    }

    var revision: Int {
        lock.withLockUnchecked { $0.core.snapshot.revision }
    }

    var stats: (allowed: Int, dropped: Int) {
        lock.withLockUnchecked { ($0.allowed, $0.dropped) }
    }

    var undeterminedNames: Int {
        lock.withLockUnchecked { $0.undetermined }
    }

    // MARK: Flows

    /// Decides a new flow. Pause bookkeeping happens under the lock before the verdict is returned.
    func newFlow(_ flow: NEFilterFlow, now: Date = Date()) -> (decision: FlowDecision, requestCheck: Bool) {
        let info = Self.info(of: flow)
        let token = SourceIdentity.token(of: flow)
        let identity = identity
        let (decider, generation) = lock.withLockUnchecked { ($0.core.decider, $0.core.generation) }
        var entry = TrackedFlow(
            info: info,
            flowClass: decider.classify(info) { identity.source(token: token) },
            generation: generation
        )
        return lock.withLockUnchecked { inner in
            Self.refresh(&entry, inner.core, identity: identity, token: token)
            let core = inner.core
            var decision = core.decider.decision(
                for: entry.flowClass, unconnected: info.unconnected, now: now,
                appLastSeen: core.appLastSeen, pathChangedAt: core.pathChangedAt
            )
            if decision == .pauseForFreshCheck, !Self.usePauseVerdict {
                decision = .drop
            }
            let current = core.decider
            Self.countUndetermined(&entry, current, &inner)
            switch decision {
            case .pauseForFreshCheck:
                inner.pausedOrder.add(flow.identifier, at: now)
                inner.paused[flow.identifier] = Paused(
                    flow: flow, token: token, entry: entry, kind: .newFlow, addedAt: now
                )
                return (decision, Self.takeCheckSlot(&inner, now: now))
            case .inspect:
                Self.track(
                    flow.identifier,
                    Tracked(flow: flow as? NEFilterSocketFlow, token: token, entry: entry),
                    &inner
                )
                inner.allowed += 1
            case .allow:
                inner.allowed += 1
            case .drop:
                inner.dropped += 1
            }
            return (decision, false)
        }
    }

    /// A chunk of data of an inspected flow. `outbound` chunks of a flow without a name are read for one.
    func data(_ flow: NEFilterFlow, outbound: Bool, offset: Int, bytes: Data, now: Date = Date())
        -> (action: DataAction, requestCheck: Bool)
    {
        let id = flow.identifier
        // Fast path: a current class, nothing to read: judge under the lock.
        let fast: (DataAction, Bool)? = lock.withLockUnchecked { inner in
            guard let tracked = inner.flows[id], tracked.entry.generation == inner.core.generation,
                  tracked.entry.info.nameFinal, tracked.entry.flowClass != .awaitingName,
                  !tracked.entry.followsEndpoint
            else { return nil }
            return Self.judge(id, flow, tracked, bytes: bytes.count, store: false, &inner, now: now)
        }
        if let fast {
            return fast
        }
        // Slow path: read the name / follow the endpoint / re-classify, outside the lock.
        let (decider, generation, existing) = lock.withLockUnchecked { inner in
            (inner.core.decider, inner.core.generation, inner.flows[id])
        }
        let token = existing?.token ?? SourceIdentity.token(of: flow)
        var tracked = existing ?? Self.untracked(
            flow,
            outbound: outbound,
            offset: offset,
            token: token,
            generation: generation
        )
        let identity = identity
        let (step, _) = FlowInspector.prepare(
            &tracked.entry,
            outbound: outbound ? (bytes, offset) : nil,
            refreshed: tracked.entry.followsEndpoint ? Self.info(of: flow) : nil,
            decider: decider,
            generation: generation,
            resolveSource: { identity.source(token: token) }
        )
        return lock.withLockUnchecked { inner in
            let core = inner.core
            Self.refresh(&tracked.entry, core, identity: identity, token: token)
            Self.countUndetermined(&tracked.entry, core.decider, &inner)
            if case let .waitForBytes(count) = step {
                Self.track(id, tracked, &inner)
                return (.wait(count), false)
            }
            return Self.judge(id, flow, tracked, bytes: bytes.count, store: true, &inner, now: now)
        }
    }

    /// The flow sent (or received) its last data in one direction.
    func complete(_ flow: NEFilterFlow, outbound: Bool, now: Date = Date()) -> CompleteAction {
        lock.withLockUnchecked { inner in
            guard var tracked = inner.flows[flow.identifier] else { return .allow }
            let core = inner.core
            let decision = core.decider.dataDecision(
                for: tracked.entry.flowClass, now: now, appLastSeen: core.appLastSeen,
                pathChangedAt: core.pathChangedAt
            )
            if decision == .drop {
                inner.flows.removeValue(forKey: flow.identifier)
                inner.dropped += 1
                return .drop
            }
            if outbound {
                tracked.outboundDone = true
            } else {
                tracked.inboundDone = true
            }
            if tracked.outboundDone, tracked.inboundDone {
                inner.flows.removeValue(forKey: flow.identifier)
                return .allow
            }
            inner.flows[flow.identifier] = tracked
            return .keepInspecting
        }
    }

    /// Timer tick: paused flows past the timeout are returned for `.drop()`; the rest (older than the grace
    /// period) are re-decided, and those no longer pausing are returned for resumption. When the app has
    /// just gone absent, affected inspected flows are dropped.
    func tick(now: Date = Date()) -> Effects {
        let becameBlocked = lock.withLockUnchecked { inner in
            let blocked = inner.core.effectivelyBlocked(now: now)
            defer { inner.sweptBlocked = blocked }
            return blocked && !inner.sweptBlocked
        }
        var effects = becameBlocked ? stateChanged(now: now) : Effects()
        lock.withLockUnchecked { inner in
            for id in inner.pausedOrder.expired(now: now, timeout: Self.pauseTimeout) {
                if let paused = inner.paused.removeValue(forKey: id) {
                    effects.expired.append((paused.flow, paused.kind))
                }
            }
            inner.dropped += effects.expired.count
            if !becameBlocked {
                effects.resumes += Self.redecidePaused(&inner, identity: identity, now: now)
            }
            effects.requestCheck = !inner.paused.isEmpty && Self.takeCheckSlot(&inner, now: now)
        }
        return effects
    }

    // MARK: Sweeps

    /// After the policy changed: re-classify inspected flows if the rules changed (outside the lock), drop
    /// those that are now affected and blocked, and re-decide paused flows.
    private func stateChanged(now: Date) -> Effects {
        let (decider, generation, outdated) = lock.withLockUnchecked { inner in
            let generation = inner.core.generation
            var outdated: [(id: UUID, entry: TrackedFlow, token: Data?)] = []
            for (id, tracked) in inner.flows where tracked.entry.generation != generation {
                outdated.append((id, tracked.entry, tracked.token))
            }
            return (inner.core.decider, generation, outdated)
        }
        let identity = identity
        var reclassified: [(id: UUID, entry: TrackedFlow)] = []
        reclassified.reserveCapacity(outdated.count)
        for item in outdated {
            var entry = item.entry
            let token = item.token
            entry.flowClass = decider.classify(entry.info) { identity.source(token: token) }
            entry.generation = generation
            reclassified.append((item.id, entry))
        }
        return lock.withLockUnchecked { inner in
            var effects = Effects()
            if inner.core.generation == generation {
                for (id, entry) in reclassified {
                    inner.flows[id]?.entry = entry
                }
            }
            let core = inner.core
            var dropped: [UUID] = []
            for (id, tracked) in inner.flows {
                guard let flow = tracked.flow, tracked.entry.generation == core.generation else { continue }
                let decision = core.decider.dataDecision(
                    for: tracked.entry.flowClass, now: now, appLastSeen: core.appLastSeen,
                    pathChangedAt: core.pathChangedAt
                )
                if decision == .drop {
                    effects.drops.append(flow)
                    dropped.append(id)
                }
            }
            for id in dropped {
                inner.flows.removeValue(forKey: id)
            }
            inner.dropped += effects.drops.count
            inner.sweptBlocked = core.effectivelyBlocked(now: now)
            effects.resumes = Self.redecidePaused(&inner, identity: identity, now: now)
            return effects
        }
    }

    // MARK: Flow info

    /// FlowInfo from a flow: host = `remoteHostname ?? url.host`, endpoint from `remoteFlowEndpoint`.
    static func info(of flow: NEFilterFlow) -> FlowInfo {
        let inbound = flow.direction == .inbound
        guard let socket = flow as? NEFilterSocketFlow else {
            return FlowInfo(host: flow.url?.host, remoteIP: nil, remotePort: 0, transport: .other, inbound: inbound)
        }
        let transport: FlowTransport = switch socket.socketProtocol {
        case IPPROTO_TCP: .tcp
        case IPPROTO_UDP: .udp
        default: .other
        }
        let host = socket.remoteHostname ?? flow.url?.host
        // Only outbound TCP without a name waits for its first bytes.
        let nameFinal = host != nil || transport != .tcp || inbound
        guard let endpoint = socket.remoteFlowEndpoint, case let .hostPort(endpointHost, port) = endpoint else {
            // Unconnected UDP: no endpoint yet.
            return FlowInfo(
                host: host, remoteIP: nil, remotePort: 0, transport: transport, inbound: inbound, nameFinal: nameFinal
            )
        }
        let address: String? = switch endpointHost {
        case let .ipv4(ipv4): "\(ipv4)"
        case let .ipv6(ipv6): "\(ipv6)"
        case let .name(name, _): (IPv4Address(name) != nil || IPv6Address(name) != nil) ? name : nil
        @unknown default: nil
        }
        return FlowInfo(
            host: host, remoteIP: address, remotePort: Int(port.rawValue), transport: transport, inbound: inbound,
            nameFinal: nameFinal
        )
    }

    // MARK: Private (call with the lock held)

    /// A flow that is not (or no longer) remembered: rebuilt from the flow; its name can only be read when
    /// this is its very first outbound chunk.
    private static func untracked(_ flow: NEFilterFlow, outbound: Bool, offset: Int, token: Data?, generation: UInt64)
        -> Tracked
    {
        var flowInfo = Self.info(of: flow)
        if !(outbound && offset == 0) {
            flowInfo.nameFinal = true
        }
        // Class and generation are filled in by `FlowInspector.prepare` (generation 0 forces it).
        return Tracked(
            flow: flow as? NEFilterSocketFlow,
            token: token,
            entry: TrackedFlow(info: flowInfo, flowClass: .unaffected, generation: generation &- 1)
        )
    }

    /// The rules changed while the class was computed outside the lock: compute it again (rare).
    private static func refresh(
        _ entry: inout TrackedFlow,
        _ core: FilterCore,
        identity: SourceIdentity,
        token: Data?
    ) {
        guard entry.generation != core.generation, entry.flowClass != .awaitingName || entry.info.nameFinal else {
            return
        }
        entry.flowClass = core.decider.classify(entry.info) { identity.source(token: token) }
        entry.generation = core.generation
    }

    private static func countUndetermined(_ entry: inout TrackedFlow, _ decider: FlowDecider, _ inner: inout Inner) {
        guard !entry.countedUndetermined, entry.info.nameFinal,
              decider.isUndeterminedName(entry.info, class: entry.flowClass)
        else { return }
        entry.countedUndetermined = true
        inner.undetermined += 1
    }

    private static func judge(
        _ id: UUID,
        _ flow: NEFilterFlow,
        _ tracked: Tracked,
        bytes: Int,
        store: Bool,
        _ inner: inout Inner,
        now: Date
    ) -> (DataAction, Bool) {
        let core = inner.core
        let decision = core.decider.dataDecision(
            for: tracked.entry.flowClass, now: now, appLastSeen: core.appLastSeen, pathChangedAt: core.pathChangedAt
        )
        switch decision {
        case .pass:
            if store {
                track(id, tracked, &inner)
            }
            return (.pass(bytes), false)
        case .drop:
            inner.flows.removeValue(forKey: id)
            inner.dropped += 1
            return (.drop, false)
        case .pause:
            inner.flows.removeValue(forKey: id)
            guard usePauseVerdict else {
                inner.dropped += 1
                return (.drop, false)
            }
            inner.pausedOrder.add(id, at: now)
            inner.paused[id] = Paused(
                flow: flow, token: tracked.token, entry: tracked.entry, kind: .data(passBytes: bytes), addedAt: now
            )
            return (.pause, takeCheckSlot(&inner, now: now))
        }
    }

    /// Re-decides paused flows older than the grace period. Those still pausing are re-added with their
    /// original time (the expiry clock keeps running); the rest are returned for resumption.
    private static func redecidePaused(_ inner: inout Inner, identity: SourceIdentity, now: Date) -> [Resume] {
        var out: [Resume] = []
        let core = inner.core
        for id in inner.pausedOrder.drain(olderThan: pauseResumeGrace, now: now) {
            guard var paused = inner.paused[id] else { continue }
            refresh(&paused.entry, core, identity: identity, token: paused.token)
            let stillPaused: Bool
            let resume: Resume
            switch paused.kind {
            case .newFlow:
                let decision = core.decider.decision(
                    for: paused.entry.flowClass, unconnected: paused.entry.info.unconnected, now: now,
                    appLastSeen: core.appLastSeen, pathChangedAt: core.pathChangedAt
                )
                stillPaused = decision == .pauseForFreshCheck
                resume = Resume(flow: paused.flow, kind: .newFlow, decision: decision, dataDecision: .pass)
                if !stillPaused {
                    switch decision {
                    case .drop: inner.dropped += 1
                    case .allow, .inspect: inner.allowed += 1
                    case .pauseForFreshCheck: break
                    }
                }
            case .data:
                let decision = core.decider.dataDecision(
                    for: paused.entry.flowClass, now: now, appLastSeen: core.appLastSeen,
                    pathChangedAt: core.pathChangedAt
                )
                stillPaused = decision == .pause
                resume = Resume(flow: paused.flow, kind: paused.kind, decision: .inspect, dataDecision: decision)
                if decision == .drop {
                    inner.dropped += 1
                }
            }
            if stillPaused {
                inner.pausedOrder.add(id, at: paused.addedAt)
                inner.paused[id] = paused
                continue
            }
            inner.paused.removeValue(forKey: id)
            let keepsInspecting = switch paused.kind {
            case .newFlow: resume.decision == .inspect
            case .data: resume.dataDecision == .pass
            }
            if keepsInspecting {
                track(
                    id,
                    Tracked(flow: paused.flow as? NEFilterSocketFlow, token: paused.token, entry: paused.entry),
                    &inner
                )
            }
            out.append(resume)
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

    /// Remembers an inspected flow; beyond `flowCacheLimit` the oldest are forgotten. The order list keeps
    /// ids of finished flows until they reach its head or it is compacted, so this stays O(1) amortized.
    private static func track(_ id: UUID, _ tracked: Tracked, _ inner: inout Inner) {
        if inner.flows.updateValue(tracked, forKey: id) == nil {
            inner.flowOrder.append(id)
        }
        while inner.flows.count > flowCacheLimit, inner.orderHead < inner.flowOrder.count {
            inner.flows.removeValue(forKey: inner.flowOrder[inner.orderHead])
            inner.orderHead += 1
        }
        if inner.flowOrder.count - inner.orderHead > 2 * flowCacheLimit || inner.orderHead > flowCacheLimit {
            let flows = inner.flows
            inner.flowOrder = inner.flowOrder[inner.orderHead...].filter { flows[$0] != nil }
            inner.orderHead = 0
        }
    }
}
