import Foundation

/// The week split by app: the apps used most over the days, each with its seconds per day, and what is left over as
/// one more series. Pure, so the same log always reads the same.
public struct ScreenAppStack: Sendable, Equatable {
    public struct Series: Sendable, Equatable, Identifiable {
        /// The app's name; nil for everything outside the top apps.
        public let app: String?
        /// Seconds on each of the days, in the order the days were given.
        public let seconds: [Double]

        public var id: String {
            app ?? "other"
        }
    }

    /// Most used app first, with the rest last when there is any.
    public let series: [Series]

    public init(log: ScreenTimeLog, days: [Date], limit: Int = 3, calendar: Calendar = .current) {
        let byKey = Dictionary(log.days.map { ($0.day, $0) }) { first, _ in first }
        let perDay = days.map { byKey[ScreenTimeLog.dayKey($0, calendar: calendar)]?.seconds ?? [:] }
        var totals: [String: Double] = [:]
        for day in perDay {
            for (app, seconds) in day {
                totals[app, default: 0] += seconds
            }
        }
        // Equal totals fall back to the name so the order never changes between draws.
        let top = totals.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
            .prefix(limit)
            .map(\.key)
        var result = top.map { app in Series(app: app, seconds: perDay.map { $0[app] ?? 0 }) }
        let rest = perDay.map { day in day.filter { !top.contains($0.key) }.values.reduce(0, +) }
        if rest.contains(where: { $0 > 0 }) {
            result.append(Series(app: nil, seconds: rest))
        }
        series = result
    }

    public var hasData: Bool {
        series.contains { $0.seconds.contains { $0 > 0 } }
    }
}
