import Foundation
@testable import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

/// Every chart, bar, ring, dot and timeline a widget draws, with the pointer on it, where the widget lets a test
/// place the pointer. Both appearances. Pixel snapshots run locally only.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct WidgetHoverSnapshotTests {
    private func hover(
        _ name: String,
        _ sizes: [WidgetSize],
        file: StaticString = #filePath,
        line: UInt = #line,
        @ViewBuilder _ view: (WidgetSize) -> some View
    ) {
        for size in sizes {
            for dark in [true, false] {
                widgetSnapshot(
                    // The same bounds `WidgetFace` gives its widget, which tooltips stay inside.
                    view(size)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .keepsTooltipsInside(),
                    size: size,
                    dark: dark,
                    named: "\(name)-\(size.rawValue)-\(dark ? "dark" : "light")",
                    file: file,
                    testName: "hover",
                    line: line
                )
            }
        }
    }

    private func context(_ kind: WidgetKind, _ size: WidgetSize) -> TimeContext {
        TimeContext(size: size, snapshot: WidgetFitSamples.snapshot(for: kind), now: sampleNow, showsSeconds: true)
    }

    private var twoDaysAgo: Date {
        Calendar.current.startOfDay(for: sampleNow).addingTimeInterval(-2 * 86400)
    }

    @Test func topAppsBars() {
        hover("top-apps-bar", [.medium, .large, .extraLarge]) { size in
            TopAppsWidget(
                size: size,
                snapshot: WidgetFitSamples.snapshot(for: .topApps),
                initialHover: CGPoint(x: 20, y: 4)
            )
        }
    }

    @Test func processRowBars() {
        hover("process-bar", [.large]) { _ in
            TopProcessRows(processes: WidgetFitSamples.processes, limit: 5, initialHover: CGPoint(x: 30, y: 4))
        }
    }

    @Test func endpointDayBars() {
        hover("endpoint-day", [.extraLarge]) { size in
            EndpointsWidget(
                size: size,
                snapshot: WidgetFitSamples.snapshot(for: .endpoints),
                initialHover: CGPoint(x: 60, y: 20)
            )
        }
    }

    @Test func mostUsedBars() {
        hover("most-used-bar", [.large, .extraLarge]) { size in
            MostUsedWidget(context: context(.mostUsed, size), initialHover: CGPoint(x: 30, y: 4))
        }
    }

    @Test func appTimeChart() {
        hover("app-time", [.medium, .extraLarge]) { size in
            AppTimeWidget(context: context(.appTime, size), chartHover: twoDaysAgo)
        }
    }

    @Test func screenTimeCharts() {
        hover("screen-time", [.extraLarge]) { size in
            ScreenTimeWidget(context: context(.screenTime, size), chartHover: twoDaysAgo)
        }
        hover("screen-time-week", [.medium, .large, .extraLarge]) { size in
            ScreenTimeWeekWidget(context: context(.screenTimeWeek, size), chartHover: twoDaysAgo)
        }
        hover("categories-chart", [.extraLarge]) { size in
            CategoriesWidget(context: context(.categories, size), chartHover: twoDaysAgo)
        }
    }

    @Test func categoryRing() {
        hover("categories-ring", [.small, .medium, .extraLarge]) { size in
            CategoriesWidget(context: context(.categories, size), donutHover: .development)
        }
    }

    @Test func breakTimeline() {
        hover("breaks-timeline", [.large, .extraLarge]) { size in
            BreaksWidget(context: context(.breaks, size), timelineHover: 0.4)
        }
    }

    @Test func yearDots() {
        hover("year-dot", [.small, .large]) { _ in
            YearInDotsWidget(now: sampleNow, initialHoverDay: 45)
        }
    }

    @Test func machineCharts() {
        var temperature = WidgetFitSamples.snapshot(for: .temperature)
        temperature.temperatureHistory = samplePoints(count: 60, step: 10, base: 52, swing: 5)
        hover("temperature", [.medium, .extraLarge]) { size in
            TemperatureWidget(size: size, snapshot: temperature, chartHover: sampleNow.addingTimeInterval(-200))
        }
        hover("fans", [.extraLarge]) { size in
            FansWidget(context: context(.fans, size), chartHover: sampleNow.addingTimeInterval(-300))
        }
        hover("network", [.medium, .large, .extraLarge]) { size in
            NetworkWidget(
                size: size,
                snapshot: WidgetFitSamples.snapshot(for: .network),
                chartHover: sampleNow.addingTimeInterval(-20)
            )
        }
        hover("disk", [.medium, .extraLarge]) { size in
            DiskActivityWidget(context: context(.diskActivity, size), chartHover: sampleNow.addingTimeInterval(-20))
        }
    }

    @Test func ratesCharts() {
        let day = WidgetFitSamples.snapshot(for: .rates).rates?.quotes.first?.history[3].date
        hover("rates", [.small, .large, .extraLarge]) { size in
            RatesWidget(context: context(.rates, size), chartHover: day)
        }
    }
}
