import Foundation
@testable import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing
import WidgetKit

/// The week split by app, with a day and a segment under the cursor. Pixel snapshots run locally only.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct ScreenTimeStackSnapshotTests {
    private let snapshot = DataSamples.screenTime

    private func chart(hover: Int? = nil, app: String? = nil) -> some View {
        let log = snapshot.screenTime
        let days = ScreenWeekStats(log: log, at: sampleNow).days
        return ScreenWeekChart(
            days: days,
            tint: Palette.purple,
            height: 104,
            stack: ScreenAppStack(log: log, days: days.map(\.date)),
            hover: hover.map { days[$0].date },
            hoverApp: app
        )
        .frame(width: 332, height: 200, alignment: .top)
    }

    @Test(arguments: [true, false])
    func perAppBars(dark: Bool) {
        widgetSnapshot(chart(), size: .large, dark: dark, named: dark ? "dark" : "light")
    }

    @Test func hoveredDay() {
        widgetSnapshot(chart(hover: 3), size: .large, dark: true, named: "day")
    }

    @Test func hoveredApp() {
        widgetSnapshot(chart(hover: 3, app: "Slack"), size: .large, dark: true, named: "app")
    }

    @Test func hoveredToday() {
        widgetSnapshot(chart(hover: 6, app: "Xcode"), size: .large, dark: true, named: "today")
    }
}
