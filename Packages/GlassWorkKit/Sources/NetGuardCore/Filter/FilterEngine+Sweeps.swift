import Foundation

/// Work of `FilterEngine` over many flows at once: classification happens outside the lock and is stored
/// only where nothing changed meanwhile.
extension FilterEngine {
    /// Flows that waited longer than `nameDeadline` for the rest of their name are dropped: an incomplete
    /// name may still turn out to be a listed one, so it is never taken as no name.
    func dropOverdueNames(now: Date, into effects: inout Effects) {
        let deadline = limits.nameDeadline
        lock.withLockUnchecked { state in
            let overdue = state.table.entries.filter { _, entry in
                guard !entry.flow.info.nameFinal, let since = entry.waitingSince else { return false }
                let age = now.timeIntervalSince(since)
                return age < 0 || age >= deadline
            }
            for id in overdue.keys {
                state.dropped += 1
                if let handle = state.table.drop(id)?.handle {
                    effects.drops.append(handle)
                }
            }
        }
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
