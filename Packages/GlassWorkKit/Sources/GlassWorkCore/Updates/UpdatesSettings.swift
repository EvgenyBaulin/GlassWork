import Foundation

public struct UpdatesSettings: Codable, Sendable, Equatable {
    private enum CodingKeys: String, CodingKey {
        case enabledSources, autoCheck, greedyCasks
    }

    public var enabledSources = Set(UpdateSourceID.allCases)
    public var autoCheck = true
    public var greedyCasks = false

    public init() {}

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let names = try container.decodeIfPresent([String].self, forKey: .enabledSources)
        enabledSources = names.map { Set($0.compactMap(UpdateSourceID.init(rawValue:))) }
            ?? Set(UpdateSourceID.allCases)
        autoCheck = try container.decodeIfPresent(Bool.self, forKey: .autoCheck) ?? true
        greedyCasks = try container.decodeIfPresent(Bool.self, forKey: .greedyCasks) ?? false
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(enabledSources.map(\.rawValue).sorted(), forKey: .enabledSources)
        try container.encode(autoCheck, forKey: .autoCheck)
        try container.encode(greedyCasks, forKey: .greedyCasks)
    }
}

/// A separate launch deadline prevents a wake or a settings edit from starting an immediate first check.
public struct UpdatesSchedule: Sendable {
    public let firstCheckDate: Date
    public var pauseReasons: Set<String> = []

    public init(launchedAt: Date = Date()) {
        firstCheckDate = launchedAt.addingTimeInterval(120)
    }

    public func nextRunDate(lastCheck: Date?, automatic: Bool, moduleEnabled: Bool) -> Date? {
        guard automatic, moduleEnabled, pauseReasons.isEmpty else { return nil }
        return max(firstCheckDate, lastCheck?.addingTimeInterval(UpdatesStore.checkInterval) ?? firstCheckDate)
    }

    public func isDue(at date: Date, lastCheck: Date?, automatic: Bool, moduleEnabled: Bool = true) -> Bool {
        nextRunDate(lastCheck: lastCheck, automatic: automatic, moduleEnabled: moduleEnabled)
            .map { date >= $0 } ?? false
    }
}
