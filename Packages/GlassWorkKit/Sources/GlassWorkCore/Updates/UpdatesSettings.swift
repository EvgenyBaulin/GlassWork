import Foundation

public struct UpdatesSettings: Codable, Sendable, Equatable {
    private enum CodingKeys: String, CodingKey {
        case enabledSources, autoCheck, greedyCasks, intervalHours, excludedIDs
    }

    public var enabledSources = Set(UpdateSourceID.allCases)
    public var autoCheck = true
    public var greedyCasks = false
    public static let intervalChoices = [1, 3, 6, 12, 24]
    public var intervalHours = 6
    /// Exact stable package IDs or aliases, never display names or patterns.
    public var excludedIDs: Set<String> = []
    public var checkInterval: TimeInterval {
        TimeInterval(Self.intervalChoices.contains(intervalHours) ? intervalHours : 6) * 3600
    }

    public func project(_ rows: [AvailableUpdate]) -> [AvailableUpdate] {
        var excluded = excludedIDs
        // Excluding any alias excludes its entire connected group, even across sources.
        var changed = true
        while changed {
            let before = excluded.count
            for row in rows where !row.deduplicationKeys.isDisjoint(with: excluded) {
                excluded.formUnion(row.deduplicationKeys)
            }
            changed = before != excluded.count
        }
        return AvailableUpdate.deduplicated(rows.filter { $0.deduplicationKeys.isDisjoint(with: excluded) })
    }

    public init() {}

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let names = try container.decodeIfPresent([String].self, forKey: .enabledSources)
        enabledSources = names.map { Set($0.compactMap(UpdateSourceID.init(rawValue:))) }
            ?? Set(UpdateSourceID.allCases)
        autoCheck = try container.decodeIfPresent(Bool.self, forKey: .autoCheck) ?? true
        greedyCasks = try container.decodeIfPresent(Bool.self, forKey: .greedyCasks) ?? false
        let hours = (try? container.decode(Int.self, forKey: .intervalHours)) ?? 6
        intervalHours = Self.intervalChoices.contains(hours) ? hours : 6
        excludedIDs = (try? container.decode(Set<String>.self, forKey: .excludedIDs)) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(enabledSources.map(\.rawValue).sorted(), forKey: .enabledSources)
        try container.encode(autoCheck, forKey: .autoCheck)
        try container.encode(greedyCasks, forKey: .greedyCasks)
        try container.encode(intervalHours, forKey: .intervalHours)
        try container.encode(excludedIDs.sorted(), forKey: .excludedIDs)
    }
}

/// A separate launch deadline prevents a wake or a settings edit from starting an immediate first check.
public struct UpdatesSchedule: Sendable {
    public let firstCheckDate: Date
    public var pauseReasons: Set<String> = []

    public init(launchedAt: Date = Date()) {
        firstCheckDate = launchedAt.addingTimeInterval(120)
    }

    public func nextRunDate(
        lastCheck: Date?,
        automatic: Bool,
        moduleEnabled: Bool,
        interval: TimeInterval = UpdatesStore.checkInterval
    ) -> Date? {
        guard automatic, moduleEnabled, pauseReasons.isEmpty else { return nil }
        return max(firstCheckDate, lastCheck?.addingTimeInterval(interval) ?? firstCheckDate)
    }

    public func isDue(
        at date: Date,
        lastCheck: Date?,
        automatic: Bool,
        moduleEnabled: Bool = true,
        interval: TimeInterval = UpdatesStore.checkInterval
    ) -> Bool {
        nextRunDate(lastCheck: lastCheck, automatic: automatic, moduleEnabled: moduleEnabled, interval: interval)
            .map { date >= $0 } ?? false
    }
}
