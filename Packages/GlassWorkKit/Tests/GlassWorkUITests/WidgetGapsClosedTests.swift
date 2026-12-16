import Foundation
@testable import GlassWorkCore
@testable import GlassWorkUI
import Testing

struct WidgetGapsClosedTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        calendar.firstWeekday = 2
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour)) ?? .distantPast
    }

    @Test func timeIsSplitFromItsPeriod() throws {
        let settings = RegionalSettings()
        let zone = try #require(TimeZone(identifier: "UTC"))
        let noon = date(2026, 11, 2, 15)
        let parts = noon.timeParts(using: settings, base: Locale(identifier: "en_US"), timeZone: zone)
        #expect(parts.time == "3:00")
        #expect(parts.period == "PM")
        let european = noon.timeParts(using: settings, base: Locale(identifier: "de_DE"), timeZone: zone)
        #expect(european.time == "15:00")
        #expect(european.period == nil)
    }

    @Test func staleTextCountsMinutesHoursAndDays() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(SnapshotAge.text(now.addingTimeInterval(-45 * 60), at: now).contains("45"))
        #expect(SnapshotAge.text(now.addingTimeInterval(-7200), at: now).contains("2"))
        #expect(SnapshotAge.text(now.addingTimeInterval(-3 * 86400), at: now).contains("3"))
    }

    @Test func dotBarsFitSixPointDotsThreePointsApart() {
        #expect(FrameDotBar.count(fitting: 177) == 20)
        #expect(FrameDotBar.count(fitting: 141) == 16)
        #expect(FrameDotBar.count(fitting: 132) == 15)
        #expect(FrameDotBar.count(fitting: 42) == 5)
    }

    @Test func snapshotsGoStaleAfterHalfAnHour() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(!SnapshotAge.isStale(now.addingTimeInterval(-1800), at: now))
        #expect(SnapshotAge.isStale(now.addingTimeInterval(-1801), at: now))
        #expect(!WidgetKind.weather.showsSnapshotAge)
        #expect(WidgetKind.endpoints.showsSnapshotAge)
    }

    @Test func wordsOpenInTheDictionary() {
        #expect(WordDictionaryLink.url(for: "serendipity")?.absoluteString == "dict:///serendipity")
        #expect(WordDictionaryLink.url(for: "ice cream")?.absoluteString == "dict:///ice%20cream")
        #expect(WordDictionaryLink.url(for: "  ") == nil)
    }
}
