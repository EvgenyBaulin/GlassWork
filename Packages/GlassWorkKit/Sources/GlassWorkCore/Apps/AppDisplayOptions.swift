import Foundation

/// Table presentation is independent of the Top Apps widget's ranking and row limit.
public struct AppDisplayOptions: Sendable, Equatable {
    public enum Column: String, Sendable, CaseIterable { case cpu, memory, history }
    public let values: [String: String]
    public init(options: [String: String] = [:]) { values = options }
    public var sort: AppUsageSort { values.choice(ItemOption.appsSort, default: .memory) }
    public var historyMinutes: Int {
        let minutes = values.number(ItemOption.appsHistoryMinutes, default: 60)
        return [15, 60, 240].contains(minutes) ? minutes : 60
    }

    public var columns: [Column] {
        Column.allCases.filter { column in
            let key = switch column {
            case .cpu: ItemOption.appsShowsCPU
            case .memory: ItemOption.appsShowsMemory
            case .history: ItemOption.appsShowsHistory
            }
            return values.flag(key, default: true)
        }
    }

    public func history(_ points: [AppUsagePoint], at date: Date) -> [AppUsagePoint] {
        guard columns.contains(.history) else { return [] }
        return points.filter { $0.date >= date.addingTimeInterval(-Double(historyMinutes) * 60) && $0.date <= date }
    }
}
