import Foundation
@testable import GlassWorkCore
import Testing

struct ScreenAppStackTests {
    private let calendar = Calendar.current
    private let today = Date(timeIntervalSince1970: 1_793_773_800)

    private func log(_ days: [(back: Int, apps: [String: Double])]) -> ScreenTimeLog {
        var log = ScreenTimeLog()
        for day in days {
            for (app, seconds) in day.apps {
                log.record(app: app, seconds: seconds, at: today.addingTimeInterval(-Double(day.back) * 86400))
            }
        }
        return log
    }

    private func dates(_ count: Int) -> [Date] {
        (0 ..< count).reversed().map { today.addingTimeInterval(-Double($0) * 86400) }
    }

    @Test func topAppsGetTheirOwnSeriesAndTheRestIsGrouped() {
        let log = log([
            (2, ["Xcode": 3000, "Safari": 600, "Mail": 100]),
            (1, ["Xcode": 1000, "Figma": 900, "Notes": 50]),
            (0, ["Safari": 2000, "Slack": 10]),
        ])
        let stack = ScreenAppStack(log: log, days: dates(3), limit: 3, calendar: calendar)
        #expect(stack.series.map(\.app) == ["Xcode", "Safari", "Figma", nil])
        #expect(stack.series[0].seconds == [3000, 1000, 0])
        #expect(stack.series[1].seconds == [600, 0, 2000])
        #expect(stack.series[3].seconds == [100, 50, 10])
        #expect(stack.hasData)
    }

    @Test func noOtherSeriesWhenEveryAppFits() {
        let stack = ScreenAppStack(log: log([(0, ["Xcode": 100])]), days: dates(2), calendar: calendar)
        #expect(stack.series.map(\.app) == ["Xcode"])
        #expect(stack.series[0].seconds == [0, 100])
    }

    @Test func emptyLogHasNoData() {
        let stack = ScreenAppStack(log: ScreenTimeLog(), days: dates(7), calendar: calendar)
        #expect(stack.series.isEmpty)
        #expect(!stack.hasData)
    }

    @Test func tiesKeepAStableOrder() {
        let tied = log([(0, ["B": 10, "A": 10, "C": 10])])
        let stack = ScreenAppStack(log: tied, days: dates(1), limit: 2, calendar: calendar)
        #expect(stack.series.map(\.app) == ["A", "B", nil])
    }
}
