import Foundation

/// Work of `FilterEngine` over many flows at once: classification happens outside the lock and is stored
/// only where nothing changed meanwhile.
extension FilterEngine {
    /// Flows that waited longer than `nameDeadline` for the rest of their name: the name is settled from
    /// the held bytes and the policy decides (outside a callback a pause is a drop).
    func settleOverdueNames(now: Date, into effects: inout Effects) {
        let deadline = limits.nameDeadline
        let (decider, generation, overdue) = lock.withLockUnchecked { state in
            let overdue = state.table.entries.filter { _, entry in
                guard !entry.flow.info.nameFinal, let since = entry.waitingSince else { return false }
                let age = now.timeIntervalSince(since)
                return age < 0 || age >= deadline
            }
            return (state.core.decider, state.core.generation, overdue)
        }
        guard !overdue.isEmpty else { return }
        let resolve = resolveSource
        var settled: [Settled] = []
        for (id, entry) in overdue {
            var entry = entry
            let token = entry.token
            let held = entry.flow.prefix.count
            _ = FlowInspector.prepare(
                &entry.flow, FlowInspector.Chunk(outbound: nil, end: true), decider: decider,
                generation: generation, resolveSource: { resolve(token) }
            )
            entry.waitingSince = nil
            settled.append(Settled(id: id, entry: entry, held: held))
        }
        lock.withLockUnchecked { state in
            guard state.core.generation == generation else { return }
            for item in settled where state.table[item.id]?.revision == item.entry.revision {
                Self.release(item, &state, now: now, into: &effects)
            }
        }
    }

    struct Settled {
        let id: UUID
        let entry: FlowTable<Handle>.Entry
        /// Outbound bytes held before the name was settled.
        let held: Int
    }

    /// Open flows classified under older rules get their class again, outside the lock.
    func reclassifyOpen() {
        let (decider, generation, outdated) = lock.withLockUnchecked { state in
            let generation = state.core.generation
            let outdated = state.table.entries.filter { $0.value.flow.generation != generation }
            return (state.core.decider, generation, outdated)
        }
        guard !outdated.isEmpty else { return }
        let resolve = resolveSource
        var updated: [(id: UUID, entry: FlowTable<Handle>.Entry)] = []
        updated.reserveCapacity(outdated.count)
        for (id, entry) in outdated where entry.flow.info.nameFinal {
            var entry = entry
            let token = entry.token
            entry.flow.flowClass = decider.classify(entry.flow.info) { resolve(token) }
            entry.flow.generation = generation
            updated.append((id, entry))
        }
        lock.withLockUnchecked { state in
            guard state.core.generation == generation else { return }
            for (id, entry) in updated {
                // Refused when the entry changed meanwhile (a name was learned): that update stays.
                state.table.commit(id, entry, expected: entry.revision, decider: state.core.decider)
            }
        }
    }

    /// Paused flows classified under older rules get their class again, outside the lock.
    func reclassifyPaused() {
        let (decider, generation, outdated) = lock.withLockUnchecked { state in
            let generation = state.core.generation
            let outdated = state.paused.filter { $0.value.entry.generation != generation }
            return (state.core.decider, generation, outdated)
        }
        guard !outdated.isEmpty else { return }
        let resolve = resolveSource
        var updated: [UUID: TrackedFlow] = [:]
        for (id, paused) in outdated {
            var entry = paused.entry
            let token = paused.token
            entry.flowClass = decider.classify(entry.info) { resolve(token) }
            entry.generation = generation
            updated[id] = entry
        }
        lock.withLockUnchecked { state in
            guard state.core.generation == generation else { return }
            for (id, entry) in updated where state.paused[id] != nil {
                state.paused[id]?.entry = entry
            }
        }
    }
}
