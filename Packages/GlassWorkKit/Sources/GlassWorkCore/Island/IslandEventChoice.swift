import Foundation

/// The kinds of events the user turned off. Ids this version does not know are kept for a newer one, and an older
/// file without the list mutes nothing.
public struct IslandMutedKinds: Codable, Sendable, Equatable {
    public private(set) var ids: [String]

    public init(ids: [String] = []) {
        self.ids = ids
    }

    public init(_ kinds: Set<IslandEventKind>) {
        ids = IslandEventKind.allCases.filter(kinds.contains).map(\.rawValue)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        ids = (try? container.decode([String].self)) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(ids)
    }

    /// The muted kinds this version knows.
    public var kinds: Set<IslandEventKind> {
        Set(ids.compactMap(IslandEventKind.init(rawValue:)))
    }

    public func allows(_ kind: IslandEventKind) -> Bool {
        !ids.contains(kind.rawValue)
    }

    public mutating func set(_ kind: IslandEventKind, allowed: Bool) {
        ids.removeAll { $0 == kind.rawValue }
        if !allowed {
            ids.append(kind.rawValue)
        }
    }
}

/// How long an event that passes (a copy, a finished build, a volume change) stays on the island.
public enum IslandEventDuration: String, Codable, CaseIterable, Sendable {
    case short, normal, long

    public var seconds: TimeInterval {
        switch self {
        case .short: IslandEventBuilder.transientDuration / 2
        case .normal: IslandEventBuilder.transientDuration
        case .long: IslandEventBuilder.transientDuration * 2
        }
    }
}
