import Foundation
@testable import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

/// Layout and hover regressions in both languages and appearances. Reference images are recorded locally.
@MainActor
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct DesignCorrectionsSnapshotTests {
    private func localized(_ render: (String) -> Void) {
        let previous = RegionalFormat.settings
        defer { RegionalFormat.apply(previous) }
        for language in [AppLanguage.english, .russian] {
            var regional = RegionalSettings()
            regional.language = language
            RegionalFormat.apply(regional)
            AppLocalization.$override.withValue(language) { render(language == .russian ? "ru" : "en") }
        }
    }

    @Test(arguments: [WidgetSize.medium, .large, .extraLarge], [true, false])
    func breaksTimelineHover(size: WidgetSize, dark: Bool) throws {
        let snapshot = DataSamples.screenTime
        let context = TimeContext(size: size, snapshot: snapshot, now: sampleNow, showsSeconds: false)
        let day = try #require(snapshot.screenTime.today(sampleNow))
        let start = try #require(day.sessions.first?.start)
        let span = max(sampleNow.timeIntervalSince(start), 1)
        let rest = try #require(day.breaks.first)
        let breakFraction = rest.start.addingTimeInterval(rest.duration / 2).timeIntervalSince(start) / span
        localized { code in
            for (name, fraction) in [("work", 0.01), ("break", breakFraction)] {
                widgetSnapshot(
                    BreaksWidget(context: context, timelineHover: CGFloat(fraction)),
                    size: size, dark: dark,
                    named: "\(code)-\(size.rawValue)-\(name)-\(dark ? "dark" : "light")"
                )
            }
        }
    }

    private var apps: WidgetSnapshot {
        var snapshot = WidgetSnapshot(date: sampleNow)
        snapshot.apps = [
            ProcessUsage(pid: 1, name: "Xcode", cpu: 38.5, memory: 3_100_000_000),
            ProcessUsage(pid: 2, name: "Safari", cpu: 14.2, memory: 1_200_000_000),
        ]
        snapshot.memory = MacHealthSnapshotTests.healthy.memory
        return snapshot
    }

    @Test(arguments: WidgetSize.allCases, [true, false])
    func topAppsMemoryAndHover(size: WidgetSize, dark: Bool) {
        localized { code in
            for ranking in [TopAppsRanking.cpu, .memory] {
                var snapshot = apps
                snapshot.topAppsOptions = TopAppsOptions(ranking: ranking)
                widgetSnapshot(
                    TopAppsWidget(
                        size: size, snapshot: snapshot,
                        initialHover: size == .small ? nil : CGPoint(x: 12, y: 4)
                    ),
                    size: size, dark: dark,
                    named: "\(code)-\(ranking.rawValue)-\(size.rawValue)-\(dark ? "dark" : "light")"
                )
            }
        }
    }

    @Test(arguments: [WidgetSize.large, .extraLarge], [true, false])
    func mostUsedHover(size: WidgetSize, dark: Bool) {
        localized { code in
            let context = TimeContext(size: size, snapshot: DataSamples.screenTime, now: sampleNow, showsSeconds: false)
            widgetSnapshot(
                MostUsedWidget(context: context, initialHover: CGPoint(x: 12, y: 4)),
                size: size, dark: dark,
                named: "\(code)-\(size.rawValue)-\(dark ? "dark" : "light")"
            )
        }
    }

    @Test(arguments: [WidgetKind.calendarMonth, .todayAtAGlance], [true, false])
    func regionalCalendarDates(kind: WidgetKind, dark: Bool) {
        var snapshot = DataSamples.today
        snapshot.events = [AgendaEvent(
            id: "planning", title: "Planning",
            start: sampleNow.addingTimeInterval(1800), end: sampleNow.addingTimeInterval(3600)
        )]
        localized { code in
            for size in WidgetSize.allCases {
                widgetSnapshot(
                    WidgetFace(kind: kind, size: size, snapshot: snapshot, now: sampleNow),
                    size: size, dark: dark,
                    named: "\(code)-\(kind.rawValue)-\(size.rawValue)-\(dark ? "dark" : "light")"
                )
            }
        }
    }
}
