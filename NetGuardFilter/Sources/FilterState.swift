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
    /// Inspected flows remembered at once; the oldest are forgotten first (and rebuilt from the flow, or
    /// dropped when their class cannot be rebuilt).
    static let flowCacheLimit = 10000
    /// A flow paused less than this long ago is never resumed: the system may not have received
    /// its `.pause()` verdict yet, and resuming a flow that is not paused is invalid.
    static let pauseResumeGrace: TimeInterval = 0.25
    /// A classification computed outside the lock is retried this often when the rules change meanwhile;
    /// after that the flow is dropped (fail closed).
    static let attempts = 4

    static let snapshotKey = "guardSnapshot"
    static let configuredKey = "guardConfigured"

    enum PauseKind {
        case newFlow
        /// A data callback was paused; resuming passes `passBytes` of that chunk.
        case data(passBytes: Int)
    }

    /// What to do with a chunk of data.
    enum DataAction: Equatable {
        case pass(Int)
        /// Hold everything and show this many bytes from the start of the chunk.
        case wait(Int)
        case drop
        case pause
    }

    enum CompleteAction { case allow, drop, keepInspecting }

    /// A verdict plus what the provider must do right after returning it.
    struct Outcome<Action> {
        var action: Action
        var requestCheck = false
        /// Forgotten flows whose class cannot be rebuilt: drop them.
        var evicted: [NEFilterSocketFlow] = []
    }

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
        /// Inspected flows that must stop now.
        var drops: [NEFilterSocketFlow] = []
        var expired: [(flow: NEFilterFlow, kind: PauseKind)] = []
        var requestCheck = false
    }

    struct Paused {
        let flow: NEFilterFlow
        let token: Data?
        var entry: TrackedFlow
        let kind: PauseKind
        let addedAt: Date
    }

    struct Inner {
        var core: FilterCore
        var allowed = 0
        var dropped = 0
        var table = FlowTable<NEFilterSocketFlow>(limit: FilterState.flowCacheLimit)
        var pausedOrder = PausedFlows<UUID>()
        var paused: [UUID: Paused] = [:]
        var lastCheckRequest: Date?
        /// Effective block state at the last sweep, to notice the app going absent.
        var sweptBlocked = false
    }

    let lock: OSAllocatedUnfairLock<Inner>
    let identity: SourceIdentity
    private let defaults: UserDefaults?
    let log = Logger(subsystem: "io.github.evgenybaulin.GlassWork.filter", category: "filter")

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
        lock.withLockUnchecked { $0.table.undetermined }
    }

    // MARK: Flows

    /// Decides a new flow. The class is computed outside the lock and stored only if the rules did not
    /// change meanwhile. Pause bookkeeping happens under the lock before the verdict is returned.
    func newFlow(_ flow: NEFilterFlow, now: Date = Date()) -> Outcome<FlowDecision> {
        let info = Self.info(of: flow)
        let token = SourceIdentity.token(of: flow)
        let identity = identity
        for _ in 0 ..< Self.attempts {
            let (decider, generation) = lock.withLockUnchecked { ($0.core.decider, $0.core.generation) }
            let entry = TrackedFlow(
                info: info,
                flowClass: decider.classify(info) { identity.source(token: token) },
                generation: generation
            )
            let outcome = lock.withLockUnchecked { inner -> Outcome<FlowDecision>? in
                guard inner.core.generation == generation else { return nil }
                return Self.admit(flow, token: token, entry: entry, &inner, now: now)
            }
            if let outcome {
                return outcome
            }
        }
        lock.withLockUnchecked { $0.dropped += 1 }
        return Outcome(action: .drop)
    }

    /// A chunk of data of an inspected flow. Outbound chunks of a flow without a name are read for one.
    func data(_ flow: NEFilterFlow, outbound: Bool, offset: Int, bytes: Data, now: Date = Date())
        -> Outcome<DataAction>
    {
        let id = flow.identifier
        // Fast path: a current class, nothing to read, nothing pending: judge under the lock.
        let fast = lock.withLockUnchecked { inner -> Outcome<DataAction>? in
            if inner.table.wasForgotten(id) {
                inner.dropped += 1
                return Outcome(action: .drop)
            }
            guard let entry = inner.table[id], entry.flow.generation == inner.core.generation,
                  entry.flow.info.nameFinal, !entry.flow.firstAuthorization
            else { return nil }
            return Self.judge(entry, flow, bytes: bytes.count, &inner, now: now)
        }
        if let fast {
            return fast
        }
        let identity = identity
        for _ in 0 ..< Self.attempts {
            let (decider, generation, existing) = lock.withLockUnchecked { inner in
                (inner.core.decider, inner.core.generation, inner.table[id])
            }
            let token = existing?.token ?? SourceIdentity.token(of: flow)
            var entry = existing ?? Self.untracked(flow, outbound: outbound, offset: offset, token: token)
            let chunk = FlowInspector.Chunk(
                outbound: outbound ? (bytes, offset) : nil,
                refreshed: entry.flow.followsEndpoint ? Self.info(of: flow) : nil
            )
            let step = FlowInspector.prepare(
                &entry.flow, chunk, decider: decider, generation: generation,
                resolveSource: { identity.source(token: token) }
            )
            let outcome = lock.withLockUnchecked { inner -> Outcome<DataAction>? in
                guard inner.core.generation == generation,
                      inner.table.commit(id, entry, expected: existing?.revision, decider: inner.core.decider),
                      let stored = inner.table[id]
                else { return nil }
                if case let .waitForBytes(count) = step {
                    return Outcome(action: .wait(count), evicted: inner.table.takeEvicted())
                }
                return Self.judge(stored, flow, bytes: bytes.count, &inner, now: now)
            }
            if let outcome {
                return outcome
            }
        }
        return lock.withLockUnchecked { inner in
            inner.table.remove(id)
            inner.dropped += 1
            return Outcome(action: .drop)
        }
    }

    /// The flow sent (or received) its last data in one direction. A flow still waiting for its name gets a
    /// final, policy-checked verdict here: the name is settled from the bytes held so far.
    func complete(_ flow: NEFilterFlow, outbound: Bool, now: Date = Date()) -> CompleteAction {
        let id = flow.identifier
        let identity = identity
        for _ in 0 ..< Self.attempts {
            let (decider, generation, existing) = lock.withLockUnchecked { inner in
                (inner.core.decider, inner.core.generation, inner.table[id])
            }
            // A forgotten flow may still have data in the other direction: never a final allow; its next
            // data is judged from the flow again.
            guard var entry = existing else { return .keepInspecting }
            let settling = outbound && !entry.flow.info.nameFinal
            if settling {
                _ = FlowInspector.prepare(
                    &entry.flow, FlowInspector.Chunk(outbound: nil, end: true), decider: decider,
                    generation: generation, resolveSource: { identity.source(token: entry.token) }
                )
            }
            let action = lock.withLockUnchecked { inner -> CompleteAction? in
                guard inner.core.generation == generation, inner.table[id]?.revision == entry.revision else {
                    return nil
                }
                let ending: Ending = settling ? .settledName : outbound ? .outbound : .inbound
                return Self.finish(id, entry, ending, &inner, now: now)
            }
            if let action {
                return action
            }
        }
        lock.withLockUnchecked { inner in
            inner.table.remove(id)
            inner.dropped += 1
        }
        return .drop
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
        reclassifyPaused()
        lock.withLockUnchecked { inner in
            for id in inner.pausedOrder.expired(now: now, timeout: Self.pauseTimeout) {
                if let paused = inner.paused.removeValue(forKey: id) {
                    effects.expired.append((paused.flow, paused.kind))
                }
            }
            inner.dropped += effects.expired.count
            if !becameBlocked {
                effects.resumes += Self.redecidePaused(&inner, now: now)
            }
            effects.requestCheck = !inner.paused.isEmpty && Self.takeCheckSlot(&inner, now: now)
            effects.drops += inner.table.takeEvicted()
        }
        return effects
    }

    // MARK: Sweeps

    /// After the policy changed: re-classify flows whose class is out of date (outside the lock, stored
    /// only where nothing changed the entry meanwhile), drop open flows that must stop, and re-decide
    /// paused flows. Entering a pause in allow-only mode drops every open flow that is not exempt.
    func stateChanged(now: Date) -> Effects {
        reclassifyOpen()
        reclassifyPaused()
        return lock.withLockUnchecked { inner in
            var effects = Effects()
            let entering = inner.core.enterStrictPause(now: now)
            let core = inner.core
            var stop: [UUID] = []
            for (id, entry) in inner.table.entries {
                let current = entry.flow.generation == core.generation
                let drops: Bool = if entering {
                    !(current && entry.flow.flowClass == .exempt)
                } else {
                    current && core.decider.dataDecision(
                        for: entry.flow.flowClass, now: now, appLastSeen: core.appLastSeen,
                        pathChangedAt: core.pathChangedAt
                    ) == .drop
                }
                if drops {
                    stop.append(id)
                }
            }
            for id in stop {
                if let handle = inner.table.remove(id)?.handle {
                    effects.drops.append(handle)
                }
            }
            if entering {
                // Open flows whose data was paused are existing flows too.
                for (id, paused) in inner.paused where paused.entry.flowClass != .exempt {
                    if case .data = paused.kind {
                        inner.paused.removeValue(forKey: id)
                        effects.expired.append((paused.flow, paused.kind))
                    }
                }
            }
            inner.dropped += effects.drops.count + effects.expired.count
            inner.sweptBlocked = core.effectivelyBlocked(now: now)
            effects.resumes = Self.redecidePaused(&inner, now: now)
            effects.drops += inner.table.takeEvicted()
            return effects
        }
    }

    /// Open flows classified under older rules get their class again, outside the lock.
    private func reclassifyOpen() {
        let (decider, generation, outdated) = lock.withLockUnchecked { inner in
            let generation = inner.core.generation
            let outdated = inner.table.entries.filter { $0.value.flow.generation != generation }
            return (inner.core.decider, generation, outdated)
        }
        guard !outdated.isEmpty else { return }
        let identity = identity
        var updated: [(id: UUID, entry: FlowTable<NEFilterSocketFlow>.Entry)] = []
        updated.reserveCapacity(outdated.count)
        for (id, entry) in outdated where entry.flow.info.nameFinal {
            var entry = entry
            let token = entry.token
            entry.flow.flowClass = decider.classify(entry.flow.info) { identity.source(token: token) }
            entry.flow.generation = generation
            updated.append((id, entry))
        }
        lock.withLockUnchecked { inner in
            guard inner.core.generation == generation else { return }
            for (id, entry) in updated {
                // Refused when the entry changed meanwhile (a name was learned): that update stays.
                inner.table.commit(id, entry, expected: entry.revision, decider: inner.core.decider)
            }
        }
    }

    /// Paused flows classified under older rules get their class again, outside the lock.
    private func reclassifyPaused() {
        let (decider, generation, outdated) = lock.withLockUnchecked { inner in
            let generation = inner.core.generation
            let outdated = inner.paused.filter { $0.value.entry.generation != generation }
            return (inner.core.decider, generation, outdated)
        }
        guard !outdated.isEmpty else { return }
        let identity = identity
        var updated: [UUID: TrackedFlow] = [:]
        for (id, paused) in outdated {
            var entry = paused.entry
            let token = paused.token
            entry.flowClass = decider.classify(entry.info) { identity.source(token: token) }
            entry.generation = generation
            updated[id] = entry
        }
        lock.withLockUnchecked { inner in
            guard inner.core.generation == generation else { return }
            for (id, entry) in updated where inner.paused[id] != nil {
                inner.paused[id]?.entry = entry
            }
        }
    }
}
