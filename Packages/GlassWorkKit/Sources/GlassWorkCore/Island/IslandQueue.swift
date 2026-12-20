import Foundation

public struct IslandQueue: Sendable, Equatable {
    public var events: [IslandEvent]
    public var compactMutedKinds: Set<IslandEventKind> = []
    public var priorities: [String: Int] = [:]

    public init(events: [IslandEvent] = []) {
        self.events = events
    }

    public var ordered: [IslandEvent] {
        events.sorted {
            let leftPriority = priorities[$0.kind.rawValue] ?? $0.kind.importance
            let rightPriority = priorities[$1.kind.rawValue] ?? $1.kind.importance
            if leftPriority != rightPriority {
                return leftPriority < rightPriority
            }
            if $0.since != $1.since {
                return $0.since > $1.since
            }
            return $0.id < $1.id
        }
    }

    // The two occupants and overflow flag describe one queue projection.
    // swiftlint:disable:next large_tuple
    public var wings: (left: IslandEvent?, right: IslandEvent?, hasMore: Bool) {
        let sorted = compactEvents
        return (sorted.first, sorted.dropFirst().first, sorted.count > 2)
    }

    public var pages: [IslandEvent] {
        ordered
    }

    public var compactEvents: [IslandEvent] {
        ordered.filter { !compactMutedKinds.contains($0.kind) }
    }

    public mutating func removeExpired(at date: Date) {
        events.removeAll { $0.expires.map { $0 <= date } ?? false }
    }

    public mutating func dismiss(id: String) {
        events.removeAll { $0.id == id }
    }
}
