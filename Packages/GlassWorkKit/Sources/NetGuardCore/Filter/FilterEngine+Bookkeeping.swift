import Foundation

/// Bookkeeping of `FilterEngine`. The `inout State` helpers run with the lock held and never evaluate
/// rules (classification happens outside the lock).
extension FilterEngine {
    /// A flow that is not (or no longer) remembered: rebuilt from the flow; its name can only be read when
    /// this is its very first outbound chunk. Its class is computed by `FlowInspector.prepare` (the
    /// generation never matches, which forces it).
    static func untracked(_ chunk: Chunk, info: FlowInfo, token: Data?) -> FlowTable<Handle>.Entry {
        var info = info
        if !(chunk.outbound && chunk.offset == 0) {
            info.nameFinal = true
        }
        return FlowTable.Entry(
            handle: chunk.handle,
            token: token,
            flow: TrackedFlow(info: info, flowClass: .unaffected, generation: .max)
        )
    }

    /// A callback for a flow that must not get data through: forgotten although it could not be rebuilt,
    /// or paused (a pause holds the whole flow; data shown in the other direction meanwhile would come
    /// without the name it was paused with). Such a flow is dropped.
    static func refusal(_ id: UUID, _ state: inout State) -> Outcome<DataAction>? {
        if state.paused.removeValue(forKey: id) != nil {
            state.table.remember(id)
            state.dropped += 1
            return Outcome(action: .drop)
        }
        guard state.table.wasForgotten(id) else { return nil }
        state.dropped += 1
        return Outcome(action: .drop)
    }

    /// A flow rebuilt from the flow itself (it was not in the table) is refused when it was forgotten or
    /// paused meanwhile, and while traffic is paused in allow-only mode: it is an existing flow then.
    static func rebuildRefusal(_ id: UUID, _ entry: FlowTable<Handle>.Entry, _ state: inout State, now: Date)
        -> Outcome<DataAction>?
    {
        if let refused = refusal(id, &state) {
            return refused
        }
        guard state.core.inStrictPause(now: now), entry.flow.flowClass != .exempt else { return nil }
        state.table.remember(id)
        state.dropped += 1
        return Outcome(action: .drop)
    }

    /// Registers a new flow under its decision.
    static func admit(_ key: FlowKey, entry: TrackedFlow, _ state: inout State, now: Date) -> Outcome<FlowDecision> {
        let (handle, id, token, limits) = (key.handle, key.id, key.token, state.limits)
        var entry = entry
        let core = state.core
        var decision = core.decider.decision(
            for: entry.flowClass, unconnected: entry.info.unconnected, now: now,
            appLastSeen: core.appLastSeen, pathChangedAt: core.pathChangedAt
        )
        if decision == .pauseForFreshCheck, !limits.usePauseVerdict {
            decision = .drop
        }
        switch decision {
        case .pauseForFreshCheck:
            state.table.noteUndetermined(&entry, decider: core.decider)
            state.pausedOrder.add(id, at: now)
            state.paused[id] = Paused(handle: handle, token: token, entry: entry, kind: .newFlow, addedAt: now)
            return Outcome(action: decision, requestCheck: takeCheckSlot(&state, now: now))
        case .inspect:
            let stored = FlowTable.Entry(handle: handle, token: token, flow: entry)
            state.table.commit(id, stored, expected: nil, decider: core.decider)
            state.allowed += 1
        case .allow:
            state.allowed += 1
        case .drop:
            state.table.noteUndetermined(&entry, decider: core.decider)
            state.dropped += 1
        }
        return Outcome(action: decision, evicted: state.table.takeEvicted())
    }

    /// Judges a chunk of a stored flow with a current class.
    static func judge(_ entry: FlowTable<Handle>.Entry, _ chunk: Chunk, _ state: inout State, now: Date)
        -> Outcome<DataAction>
    {
        let (id, bytes, core) = (chunk.id, chunk.bytes.count, state.core)
        let decision = core.decider.dataDecision(
            for: entry.flow.flowClass, now: now, appLastSeen: core.appLastSeen, pathChangedAt: core.pathChangedAt,
            firstAuthorization: entry.flow.firstAuthorization
        )
        switch decision {
        case .pass:
            // A chunk judged before the name was read (a server that speaks first) is not the flow's first
            // authorization: that comes with the name.
            if entry.flow.authorizationPending, entry.flow.info.nameFinal {
                var authorized = entry
                authorized.flow.authorizationPending = false
                state.table.commit(id, authorized, expected: entry.revision, decider: core.decider)
            }
            return Outcome(action: .pass(bytes), evicted: state.table.takeEvicted())
        case .drop:
            state.table.drop(id)
            state.dropped += 1
            return Outcome(action: .drop, evicted: state.table.takeEvicted())
        case .pause:
            state.table.remove(id)
            guard state.limits.usePauseVerdict else {
                state.table.remember(id)
                state.dropped += 1
                return Outcome(action: .drop, evicted: state.table.takeEvicted())
            }
            state.pausedOrder.add(id, at: now)
            state.paused[id] = Paused(
                handle: chunk.handle, token: entry.token, entry: entry.flow, kind: .data(passBytes: bytes), addedAt: now
            )
            return Outcome(action: .pause, requestCheck: takeCheckSlot(&state, now: now))
        }
    }

    enum Ending: Equatable {
        case outbound, inbound
        /// The end of the outbound data of a flow whose name was just settled from the `held` bytes: its
        /// first authorization, so the held bytes go out or the flow is dropped.
        case settledName(held: Int)
    }

    /// The last data in one direction.
    static func finish(
        _ id: UUID,
        _ entry: FlowTable<Handle>.Entry,
        _ ending: Ending,
        _ state: inout State,
        now: Date
    ) -> CompleteAction {
        let core = state.core
        var held: Int?
        if case let .settledName(count) = ending {
            held = count
        }
        let decision = core.decider.dataDecision(
            for: entry.flow.flowClass, now: now, appLastSeen: core.appLastSeen, pathChangedAt: core.pathChangedAt,
            firstAuthorization: held != nil || entry.flow.firstAuthorization
        )
        guard decision == .pass else {
            // Nothing more will come in this direction to wait for: a pause is a drop here.
            state.table.drop(id)
            state.dropped += 1
            return .drop
        }
        var done = entry
        if ending == .inbound {
            done.inboundDone = true
        } else {
            done.outboundDone = true
        }
        if done.outboundDone, done.inboundDone {
            state.table.remove(id)
            return .allow
        }
        if held != nil {
            done.flow.authorizationPending = false
            done.waitingSince = nil
        }
        state.table.commit(id, done, expected: entry.revision, decider: core.decider)
        guard let held, held > 0 else { return .keepInspecting }
        return .release(held)
    }

    /// A wait that would take the held bytes of all flows over the budget: the flow is dropped. Checked
    /// and reserved under the lock, so concurrent callbacks cannot overshoot together.
    static func overBudget(_ id: UUID, _ entry: FlowTable<Handle>.Entry, _ state: inout State)
        -> Outcome<DataAction>?
    {
        let added = entry.flow.prefix.count - (state.table[id]?.flow.prefix.count ?? 0)
        guard state.table.heldBytes + added > state.limits.heldBytesBudget else { return nil }
        state.table.drop(id)
        state.dropped += 1
        return Outcome(action: .drop, evicted: state.table.takeEvicted())
    }

    /// Re-decides paused flows older than the grace period. Those still pausing (or whose class is from
    /// older rules, re-classified on the next tick) are re-added with their original time (the expiry clock
    /// keeps running); the rest are returned for resumption.
    static func redecidePaused(_ state: inout State, now: Date) -> [Resume] {
        var out: [Resume] = []
        for id in state.pausedOrder.drain(olderThan: state.limits.pauseResumeGrace, now: now) {
            guard let paused = state.paused[id] else { continue }
            guard paused.entry.generation == state.core.generation,
                  let resume = resumption(of: paused, &state, now: now)
            else {
                state.pausedOrder.add(id, at: paused.addedAt)
                continue
            }
            state.paused.removeValue(forKey: id)
            let resumed = keepInspecting(id, paused, resume, &state)
            if resumed.decision == .drop || resumed.dataDecision == .drop {
                state.table.remember(id)
            }
            out.append(resumed)
        }
        return out
    }

    /// Stores a resumed flow that stays inspected. If an entry appeared under its id meanwhile, the
    /// resumed flow could not be followed any more: it is dropped instead.
    private static func keepInspecting(_ id: UUID, _ paused: Paused, _ resume: Resume, _ state: inout State)
        -> Resume
    {
        let keeps = switch paused.kind {
        case .newFlow: resume.decision == .inspect
        case .data: resume.dataDecision == .pass
        }
        guard keeps else { return resume }
        var entry = paused.entry
        if case .data = paused.kind, entry.info.nameFinal {
            entry.authorizationPending = false
        }
        let stored = FlowTable.Entry(handle: paused.handle, token: paused.token, flow: entry)
        if state.table.commit(id, stored, expected: nil, decider: state.core.decider) {
            return resume
        }
        if case .newFlow = paused.kind {
            state.allowed -= 1
        }
        state.dropped += 1
        return Resume(handle: paused.handle, kind: paused.kind, decision: .drop, dataDecision: .drop)
    }

    /// The new verdict of a paused flow, counted; nil while it still has to wait.
    private static func resumption(of paused: Paused, _ state: inout State, now: Date) -> Resume? {
        let core = state.core
        switch paused.kind {
        case .newFlow:
            let decision = core.decider.decision(
                for: paused.entry.flowClass, unconnected: paused.entry.info.unconnected, now: now,
                appLastSeen: core.appLastSeen, pathChangedAt: core.pathChangedAt
            )
            switch decision {
            case .pauseForFreshCheck: return nil
            case .drop: state.dropped += 1
            case .allow, .inspect: state.allowed += 1
            }
            return Resume(handle: paused.handle, kind: .newFlow, decision: decision, dataDecision: .pass)
        case .data:
            let decision = core.decider.dataDecision(
                for: paused.entry.flowClass, now: now, appLastSeen: core.appLastSeen,
                pathChangedAt: core.pathChangedAt, firstAuthorization: paused.entry.firstAuthorization
            )
            switch decision {
            case .pause: return nil
            case .drop: state.dropped += 1
            case .pass: break
            }
            return Resume(handle: paused.handle, kind: paused.kind, decision: .inspect, dataDecision: decision)
        }
    }

    /// Drops the open flows that must stop under the current policy. `entering` (a strict pause has just
    /// begun) drops every flow that is not exempt, including paused data.
    static func sweep(_ state: inout State, entering: Bool, now: Date) -> Effects {
        var effects = Effects()
        let core = state.core
        var stop: [UUID] = []
        for (id, entry) in state.table.entries {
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
            if let handle = state.table.drop(id)?.handle {
                effects.drops.append(handle)
            }
        }
        if entering {
            // Open flows whose data was paused are existing flows too.
            for (id, paused) in state.paused where paused.entry.flowClass != .exempt {
                if case .data = paused.kind {
                    state.paused.removeValue(forKey: id)
                    state.table.remember(id)
                    effects.expired.append((paused.handle, paused.kind))
                }
            }
        }
        state.dropped += stop.count + effects.expired.count
        return effects
    }

    static func takeCheckSlot(_ state: inout State, now: Date) -> Bool {
        if let last = state.lastCheckRequest, now.timeIntervalSince(last) >= 0,
           now.timeIntervalSince(last) < state.limits.checkNowInterval
        {
            return false
        }
        state.lastCheckRequest = now
        return true
    }
}
