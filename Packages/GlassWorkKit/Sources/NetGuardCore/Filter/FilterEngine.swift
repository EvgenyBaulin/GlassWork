import Foundation
import os

// @unchecked: all mutable state is inside `lock`; handles are only stored and handed back to the caller,
// never used here, and `resolveSource` is a `@Sendable` closure.
/// The filter's per-flow policy, independent of NetworkExtension: the policy state (`FilterCore`), the
/// flows it keeps inspecting, paused flows and counters, under one unfair lock. `Handle` is whatever the
/// caller needs to act on a flow later (resume, update or drop it).
///
/// Rules are evaluated outside the lock on an immutable copy of the decider; a result is stored only if
/// the rules and the flow's entry did not change meanwhile, otherwise it is computed again, and after
/// `Limits.attempts` tries the flow is dropped.
public final class FilterEngine<Handle>: @unchecked Sendable {
    public struct Limits: Sendable {
        /// Inspected flows remembered at once; the oldest are forgotten first (and rebuilt from the flow,
        /// or dropped when their class cannot be rebuilt).
        public var flowCacheLimit = 10000
        /// Outbound bytes held by all flows while their names are read; past it, a flow's name is settled
        /// from what it has sent so far.
        public var heldBytesBudget = 8 * 1024 * 1024
        /// A flow still waiting for its name after this long is settled from the bytes it has sent.
        public var nameDeadline: TimeInterval = 2
        /// Paused flows older than this are resumed with a drop (UDP is dropped by the OS at 10 s anyway).
        public var pauseTimeout: Duration = .seconds(5)
        /// A flow paused less than this long ago is never resumed: the system may not have received its
        /// pause verdict yet, and resuming a flow that is not paused is invalid.
        public var pauseResumeGrace: TimeInterval = 0.25
        /// A fresh country check is requested at most this often while flows are paused.
        public var checkNowInterval: TimeInterval = 1
        public var attempts = 4
        /// When false, a pause becomes a drop (fail closed), for systems where pausing does not work.
        public var usePauseVerdict = true

        public init() {}
    }

    public enum PauseKind: Equatable, Sendable {
        case newFlow
        /// A data callback was paused; resuming passes `passBytes` of that chunk.
        case data(passBytes: Int)
    }

    /// What to do with a chunk of data.
    public enum DataAction: Equatable, Sendable {
        case pass(Int)
        /// Hold everything and show this many bytes from the start of the chunk.
        case wait(Int)
        case drop
        case pause
    }

    /// What to do at the end of the data in one direction.
    public enum CompleteAction: Equatable, Sendable {
        case allow
        case drop
        case keepInspecting
        /// Pass this many held bytes (counted from the first byte not yet passed) and keep inspecting.
        case release(Int)
    }

    /// A verdict plus what the caller must do right after returning it.
    public struct Outcome<Action> {
        public var action: Action
        public var requestCheck = false
        /// Forgotten flows whose class cannot be rebuilt: drop them.
        public var evicted: [Handle] = []
    }

    public struct Resume {
        public let handle: Handle
        public let kind: PauseKind
        /// For `.newFlow`.
        public let decision: FlowDecision
        /// For `.data`.
        public let dataDecision: DataDecision
    }

    /// Side effects of a state change for the caller to carry out after the lock is released.
    public struct Effects {
        public var resumes: [Resume] = []
        /// Inspected flows that must stop now.
        public var drops: [Handle] = []
        /// Paused flows to resume with a drop.
        public var expired: [(handle: Handle, kind: PauseKind)] = []
        /// Flows whose name wait ended: pass this many held outbound bytes and keep inspecting.
        public var releases: [(handle: Handle, bytes: Int)] = []
        public var requestCheck = false

        public init() {}
    }

    struct Paused {
        let handle: Handle
        let token: Data?
        var entry: TrackedFlow
        let kind: PauseKind
        let addedAt: Date
    }

    struct State {
        let limits: Limits
        var core: FilterCore
        var allowed = 0
        var dropped = 0
        var table: FlowTable<Handle>
        var pausedOrder = PausedFlows<UUID>()
        var paused: [UUID: Paused] = [:]
        var lastCheckRequest: Date?
        /// Effective block state at the last sweep, to notice the app going absent.
        var sweptBlocked = false
        var persistSequence: UInt64 = 0
    }

    public let limits: Limits
    let lock: OSAllocatedUnfairLock<State>
    let resolveSource: @Sendable (Data?) -> FlowSource

    /// `resolveSource` verifies the signing identity behind a flow's audit token.
    public init(core: FilterCore, limits: Limits = Limits(), resolveSource: @escaping @Sendable (Data?) -> FlowSource) {
        self.limits = limits
        self.resolveSource = resolveSource
        lock = OSAllocatedUnfairLock(uncheckedState: State(
            limits: limits, core: core, table: FlowTable(limit: limits.flowCacheLimit)
        ))
    }

    // MARK: Policy state

    public var core: FilterCore {
        lock.withLockUnchecked { $0.core }
    }

    public var stats: (allowed: Int, dropped: Int) {
        lock.withLockUnchecked { ($0.allowed, $0.dropped) }
    }

    public var undeterminedNames: Int {
        lock.withLockUnchecked { $0.table.undetermined }
    }

    public struct Applied {
        public let result: FilterCore.ApplyResult
        /// What to write to storage, outside the lock.
        public let persist: FilterCore.Persist?
        /// Orders the storage writes: a write with a lower sequence than one already done is skipped.
        public let sequence: UInt64
        public let effects: Effects
    }

    /// Adopts `prepared` (`FilterCore.prepare(data)`, decoded outside the lock).
    public func apply(_ prepared: FlowDecider?, data: Data, connection: UInt64, now: Date) -> Applied {
        let (applied, sequence) = lock.withLockUnchecked { state in
            let applied = state.core.apply(prepared, data: data, connection: connection, now: now)
            state.persistSequence &+= 1
            return (applied, state.persistSequence)
        }
        let effects: Effects = switch applied.0 {
        case .adopted, .undecodable: stateChanged(now: now)
        case .ignoredStale, .rejectedOldConnection: Effects()
        }
        return Applied(result: applied.0, persist: applied.1, sequence: sequence, effects: effects)
    }

    public func heartbeat(connection: UInt64, now: Date) {
        lock.withLockUnchecked { _ = $0.core.heartbeat(connection: connection, now: now) }
    }

    /// Returns nil when the message did not come from the connection in force.
    public func appLeaving(connection: UInt64, now: Date) -> Effects? {
        let left = lock.withLockUnchecked { $0.core.appLeaving(connection: connection) }
        return left ? stateChanged(now: now) : nil
    }

    /// Returns nil when the path did not really change.
    public func pathUpdate(_ signature: PathSignature, now: Date) -> Effects? {
        let changed = lock.withLockUnchecked { $0.core.pathUpdate(signature, now: now) }
        guard changed else { return nil }
        var effects = stateChanged(now: now)
        effects.requestCheck = lock.withLockUnchecked { Self.takeCheckSlot(&$0, now: now) }
        return effects
    }

    // MARK: Flows

    /// Decides a new flow. Pause bookkeeping happens under the lock before the verdict is returned.
    public func newFlow(_ handle: Handle, id: UUID, info: FlowInfo, token: Data?, now: Date) -> Outcome<FlowDecision> {
        let resolve = resolveSource
        for _ in 0 ..< limits.attempts {
            let (decider, generation) = lock.withLockUnchecked { ($0.core.decider, $0.core.generation) }
            let entry = TrackedFlow(
                info: info,
                flowClass: decider.classify(info) { resolve(token) },
                generation: generation
            )
            let outcome = lock.withLockUnchecked { state -> Outcome<FlowDecision>? in
                guard state.core.generation == generation else { return nil }
                return Self.admit(FlowKey(handle: handle, id: id, token: token), entry: entry, &state, now: now)
            }
            if let outcome {
                return outcome
            }
        }
        lock.withLockUnchecked { $0.dropped += 1 }
        return Outcome(action: .drop)
    }

    /// A chunk of data of an inspected flow. Outbound chunks of a flow without a name are read for one.
    /// `describe` gives the flow's current info and audit token; it is called outside the lock, only when
    /// the flow has to be rebuilt or follows its endpoint.
    public func data(_ chunk: Chunk, now: Date, describe: () -> (info: FlowInfo, token: Data?)) -> Outcome<DataAction> {
        let id = chunk.id
        let fast = lock.withLockUnchecked { state -> Outcome<DataAction>? in
            if let refused = Self.refusal(id, &state) {
                return refused
            }
            guard let entry = state.table[id], entry.flow.generation == state.core.generation,
                  entry.flow.info.nameFinal, !entry.flow.firstAuthorization
            else { return nil }
            return Self.judge(entry, chunk, &state, now: now)
        }
        if let fast {
            return fast
        }
        for _ in 0 ..< limits.attempts {
            if let outcome = inspect(chunk, now: now, describe: describe) {
                return outcome
            }
        }
        return lock.withLockUnchecked { state in
            state.table.remove(id)
            state.dropped += 1
            return Outcome(action: .drop)
        }
    }

    /// Data shown for a flow: `offset` is where `bytes` start in its stream.
    public struct Chunk {
        public let handle: Handle
        public let id: UUID
        public let outbound: Bool
        public let offset: Int
        public let bytes: Data

        public init(handle: Handle, id: UUID, outbound: Bool, offset: Int, bytes: Data) {
            self.handle = handle
            self.id = id
            self.outbound = outbound
            self.offset = offset
            self.bytes = bytes
        }
    }

    struct FlowKey {
        let handle: Handle
        let id: UUID
        let token: Data?
    }

    /// One attempt of the slow path; nil when the rules or the entry changed meanwhile.
    private func inspect(_ chunk: Chunk, now: Date, describe: () -> (info: FlowInfo, token: Data?))
        -> Outcome<DataAction>?
    {
        let id = chunk.id
        let read = lock.withLockUnchecked { state -> Read in
            if let refused = Self.refusal(id, &state) {
                return .refused(refused)
            }
            return .ready(Snapshot(
                decider: state.core.decider, generation: state.core.generation, existing: state.table[id],
                heldBytes: state.table.heldBytes
            ))
        }
        let snapshot: Snapshot
        switch read {
        case let .refused(outcome): return outcome
        case let .ready(value): snapshot = value
        }
        var entry: FlowTable<Handle>.Entry
        if let existing = snapshot.existing {
            entry = existing
        } else {
            let (info, token) = describe()
            entry = Self.untracked(chunk, info: info, token: token)
        }
        let step = prepare(&entry, chunk, snapshot, now: now, describe: describe)
        return lock.withLockUnchecked { state -> Outcome<DataAction>? in
            guard state.core.generation == snapshot.generation else { return nil }
            if snapshot.existing == nil, let refused = Self.rebuildRefusal(id, entry, &state, now: now) {
                return refused
            }
            guard state.table.commit(id, entry, expected: snapshot.existing?.revision, decider: state.core.decider),
                  let stored = state.table[id]
            else { return nil }
            if case let .waitForBytes(count) = step {
                return Outcome(action: .wait(count), evicted: state.table.takeEvicted())
            }
            return Self.judge(stored, chunk, &state, now: now)
        }
    }

    struct Snapshot {
        let decider: FlowDecider
        let generation: UInt64
        let existing: FlowTable<Handle>.Entry?
        let heldBytes: Int
    }

    enum Read {
        case refused(Outcome<DataAction>)
        case ready(Snapshot)
    }

    /// Brings the entry's class up to date for this chunk (outside the lock). A wait that would take the
    /// held bytes over the budget settles the name from what has arrived instead.
    private func prepare(
        _ entry: inout FlowTable<Handle>.Entry,
        _ chunk: Chunk,
        _ snapshot: Snapshot,
        now: Date,
        describe: () -> (info: FlowInfo, token: Data?)
    ) -> FlowInspector.Step {
        let token = entry.token
        let resolve = resolveSource
        let inspected = FlowInspector.Chunk(
            outbound: chunk.outbound ? (chunk.bytes, chunk.offset) : nil,
            refreshed: entry.flow.followsEndpoint ? describe().info : nil
        )
        let before = entry.flow.prefix.count
        var step = FlowInspector.prepare(
            &entry.flow, inspected, decider: snapshot.decider, generation: snapshot.generation,
            resolveSource: { resolve(token) }
        )
        if case .waitForBytes = step,
           snapshot.heldBytes + entry.flow.prefix.count - before > limits.heldBytesBudget
        {
            step = FlowInspector.prepare(
                &entry.flow, FlowInspector.Chunk(outbound: nil, end: true), decider: snapshot.decider,
                generation: snapshot.generation, resolveSource: { resolve(token) }
            )
        }
        if case .waitForBytes = step {
            entry.waitingSince = entry.waitingSince ?? now
        } else {
            entry.waitingSince = nil
        }
        return step
    }

    /// The flow sent (or received) its last data in one direction. A flow still waiting for its name gets
    /// a policy-checked verdict here: the name is settled from the bytes held so far, and they are passed
    /// or the flow is dropped; its inbound data stays inspected.
    public func complete(id: UUID, outbound: Bool, now: Date) -> CompleteAction {
        let resolve = resolveSource
        for _ in 0 ..< limits.attempts {
            let read = lock.withLockUnchecked { state -> Snapshot? in
                guard Self.refusal(id, &state) == nil else { return nil }
                return Snapshot(
                    decider: state.core.decider, generation: state.core.generation, existing: state.table[id],
                    heldBytes: state.table.heldBytes
                )
            }
            guard let read else { return .drop }
            let decider = read.decider, generation = read.generation
            // A forgotten flow may still have data in the other direction: never a final allow; its next
            // data is judged from the flow again.
            guard var entry = read.existing else { return .keepInspecting }
            let settling = outbound && !entry.flow.info.nameFinal
            let held = entry.flow.prefix.count
            if settling {
                let token = entry.token
                _ = FlowInspector.prepare(
                    &entry.flow, FlowInspector.Chunk(outbound: nil, end: true), decider: decider,
                    generation: generation, resolveSource: { resolve(token) }
                )
            }
            let action = lock.withLockUnchecked { state -> CompleteAction? in
                guard state.core.generation == generation, state.table[id]?.revision == entry.revision else {
                    return nil
                }
                let ending: Ending = settling ? .settledName(held: held) : outbound ? .outbound : .inbound
                return Self.finish(id, entry, ending, &state, now: now)
            }
            if let action {
                return action
            }
        }
        lock.withLockUnchecked { state in
            state.table.remove(id)
            state.dropped += 1
        }
        return .drop
    }

    // MARK: Timer

    /// Timer tick: refreshes the strict pause (the app may have gone or come back without any message),
    /// settles flows that waited too long for their name, drops paused flows past the timeout, and
    /// re-decides the rest of the paused flows.
    public func tick(now: Date) -> Effects {
        let refresh = lock.withLockUnchecked { state in
            let blocked = state.core.effectivelyBlocked(now: now)
            let becameBlocked = blocked && !state.sweptBlocked
            state.sweptBlocked = blocked
            return becameBlocked || state.core.strictPauseChanged(now: now)
        }
        var effects = refresh ? stateChanged(now: now) : Effects()
        reclassifyPaused()
        settleOverdueNames(now: now, into: &effects)
        lock.withLockUnchecked { state in
            for id in state.pausedOrder.expired(now: now, timeout: limits.pauseTimeout) {
                if let paused = state.paused.removeValue(forKey: id) {
                    effects.expired.append((paused.handle, paused.kind))
                    state.dropped += 1
                }
            }
            if !refresh {
                effects.resumes += Self.redecidePaused(&state, now: now)
            }
            effects.requestCheck = effects.requestCheck
                || (!state.paused.isEmpty && Self.takeCheckSlot(&state, now: now))
            effects.drops += state.table.takeEvicted()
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
        return lock.withLockUnchecked { state in
            let entering = state.core.enterStrictPause(now: now)
            var effects = Self.sweep(&state, entering: entering, now: now)
            state.sweptBlocked = state.core.effectivelyBlocked(now: now)
            effects.resumes = Self.redecidePaused(&state, now: now)
            effects.drops += state.table.takeEvicted()
            return effects
        }
    }
}
