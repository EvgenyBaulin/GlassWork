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

    public var excluded: [String] = []
    public var pinned: [String] = []
    public var usesProcesses = false
    public var normalizesCPU = false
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
        excluded = (options[ItemOption.excludedTopApps] ?? "").split(separator: "\n").map(String.init)
        pinned = (options[ItemOption.pinnedTopApps] ?? "").split(separator: "\n").map(String.init)
        usesProcesses = options.flag(ItemOption.topAppsProcesses, default: false)
        normalizesCPU = options.flag(ItemOption.normalizesCPU, default: false)
        ranking = options[ItemOption.topAppsRanking].flatMap(TopAppsRanking.init) ?? .cpu
        count = options[ItemOption.topAppsCount].flatMap(Int.init).flatMap { Self.counts.contains($0) ? $0 : nil }
        averageOver = options[ItemOption.topAppsAverage].flatMap(TopAppsAverage.init) ?? .now
    }

    private enum CodingKeys: String, CodingKey {
        case ranking, count, averageOver, excluded, pinned, usesProcesses, normalizesCPU
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        excluded = try container.decodeIfPresent([String].self, forKey: .excluded) ?? []
        pinned = try container.decodeIfPresent([String].self, forKey: .pinned) ?? []
        usesProcesses = try container.decodeIfPresent(Bool.self, forKey: .usesProcesses) ?? false
        normalizesCPU = try container.decodeIfPresent(Bool.self, forKey: .normalizesCPU) ?? false
        ranking = (try? container.decodeIfPresent(TopAppsRanking.self, forKey: .ranking)) ?? .cpu
        count = try container.decodeIfPresent(Int.self, forKey: .count).flatMap { Self.counts.contains($0) ? $0 : nil }
        averageOver = (try? container.decodeIfPresent(TopAppsAverage.self, forKey: .averageOver)) ?? .now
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
        let candidates: [ProcessUsage] = if usesProcesses {
            snapshot.processes
        } else if averageOver != .now, let averages = snapshot.topAppsAverages, !averages.isEmpty {
            averages
        } else {
            ranking == .cpu ? snapshot.topUsage : (snapshot.memoryApps ?? snapshot.apps ?? snapshot.processes)
        }
        return project(
            candidates,
            cores: (snapshot.cpuInfo.map { $0.performanceCores + $0.efficiencyCores } ?? 1),
            limit: limit
        )
    }

    public func project(_ candidates: [ProcessUsage], cores: Int = 1, limit: Int) -> [ProcessUsage] {
        let ordered = candidates.filter { !excluded.contains($0.bundleID ?? $0.name) && !excluded.contains($0.name) }
            .sorted { left, right in
                let leftIndex = pinned.firstIndex(of: left.bundleID ?? left.name) ?? pinned
                    .firstIndex(of: left.name) ?? pinned
                    .count
                let rightIndex = pinned.firstIndex(of: right.bundleID ?? right.name) ?? pinned
                    .firstIndex(of: right.name) ?? pinned.count
                if leftIndex != rightIndex { return leftIndex < rightIndex }
                let x = ranking == .cpu ? left.cpu : Double(left.memory)
                let y = ranking == .cpu ? right.cpu : Double(right.memory)
                return x == y ? (left.name, left.pid) < (right.name, right.pid) : x > y
            }
        return ordered.prefix(limit).map { process in
            var result = process
            if normalizesCPU { result.cpu /= Double(max(1, cores)) }
            return result
        }
    }
}
