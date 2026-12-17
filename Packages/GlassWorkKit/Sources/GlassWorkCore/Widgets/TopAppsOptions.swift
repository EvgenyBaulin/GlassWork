import Foundation

public enum TopAppsRanking: String, Codable, Sendable, CaseIterable {
    case cpu, memory
}

public enum TopAppsAverage: String, Codable, Sendable, CaseIterable {
    case now, oneMinute, fiveMinutes

    public var duration: TimeInterval {
        switch self {
        case .now: 0
        case .oneMinute: 60
        case .fiveMinutes: 300
        }
    }
}

/// How the Top Apps widget ranks and how many apps it lists. The widget cannot read Settings, so the app
/// copies this into the snapshot.
public struct TopAppsOptions: Codable, Sendable, Equatable {
    public static let counts = [3, 5, 8]
    /// The small and medium sizes have room for this many rows, whatever was asked for.
    public static let compactLimit = 4

    public var ranking = TopAppsRanking.cpu
    /// One of `counts`. Nil lists what fits the size, as the widget did before there was a choice.
    public var count: Int?
    public var averageOver = TopAppsAverage.now

    public init(ranking: TopAppsRanking = .cpu, count: Int? = nil, averageOver: TopAppsAverage = .now) {
        self.ranking = ranking
        self.count = count
        self.averageOver = averageOver
    }

    public init(options: [String: String]) {
        ranking = options[ItemOption.topAppsRanking].flatMap(TopAppsRanking.init) ?? .cpu
        count = options[ItemOption.topAppsCount].flatMap(Int.init).flatMap { Self.counts.contains($0) ? $0 : nil }
        averageOver = options[ItemOption.topAppsAverage].flatMap(TopAppsAverage.init) ?? .now
    }

    private enum CodingKeys: String, CodingKey {
        case ranking, count, averageOver
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        ranking = try container.decodeIfPresent(TopAppsRanking.self, forKey: .ranking) ?? .cpu
        count = try container.decodeIfPresent(Int.self, forKey: .count)
        averageOver = try container.decodeIfPresent(TopAppsAverage.self, forKey: .averageOver) ?? .now
    }

    /// Writes the ranking into a module's options, the way the settings pane does.
    public static func set(_ ranking: TopAppsRanking, in options: inout [String: String]) {
        options[ItemOption.topAppsRanking] = ranking.rawValue
    }

    /// Rows for a widget size. Small and medium keep to what fits.
    public func limit(for size: WidgetSize) -> Int {
        let compact = size == .small || size == .medium
        guard let count else { return compact ? Self.compactLimit : 10 }
        return compact ? min(count, Self.compactLimit) : count
    }

    /// The processes in the order the widget lists them. CPU needs two reads, so memory ranks from apps even
    /// before the CPU of any app is known.
    public func ranked(_ snapshot: WidgetSnapshot, limit: Int) -> [ProcessUsage] {
        // No averages yet (the first reads, or a gap between them): today's figures rather than an empty list.
        if averageOver != .now, let averages = snapshot.topAppsAverages, !averages.isEmpty {
            let ordered = averages.sorted { ranking == .cpu ? $0.cpu > $1.cpu : $0.memory > $1.memory }
            return Array(ordered.prefix(limit))
        }
        let ordered = switch ranking {
        case .cpu: snapshot.topUsage.sorted { $0.cpu > $1.cpu }
        case .memory: (snapshot.memoryApps ?? snapshot.apps ?? snapshot.processes).sorted { $0.memory > $1.memory }
        }
        return Array(ordered.prefix(limit))
    }
}
