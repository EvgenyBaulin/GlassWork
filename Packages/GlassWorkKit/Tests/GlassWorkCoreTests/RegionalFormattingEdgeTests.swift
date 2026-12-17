import Foundation
@testable import GlassWorkCore
import Testing

struct RegionalFormattingEdgeTests {
    private func settings(_ format: TimeFormat) -> RegionalSettings {
        var settings = RegionalSettings()
        settings.timeFormat = format
        return settings
    }

    @Test func midnightAndNoonHaveDifferentPeriods() {
        let midnight = Date(timeIntervalSince1970: 0)
        let noon = midnight.addingTimeInterval(12 * 3600)
        let locale = Locale(identifier: "en_US_POSIX")
        let morning = midnight.timeParts(using: settings(.twelveHour), base: locale, timeZone: .gmt)
        let afternoon = noon.timeParts(using: settings(.twelveHour), base: locale, timeZone: .gmt)
        #expect(morning.time == "12:00" && morning.period == "AM")
        #expect(afternoon.time == "12:00" && afternoon.period == "PM")
    }

    @Test func twentyFourHourClockHasNoPeriodAcrossADateBoundary() throws {
        let zone = try #require(TimeZone(secondsFromGMT: -3600))
        let parts = Date(timeIntervalSince1970: 0).timeParts(
            using: settings(.twentyFourHour), base: Locale(identifier: "de_DE"), timeZone: zone
        )
        #expect(parts.time == "23:00")
        #expect(parts.period == nil)
    }

    @Test func leadingPeriodStaysAttachedToTheTime() {
        let date = Date(timeIntervalSince1970: 0)
        let locale = Locale(identifier: "ko_KR")
        let choice = settings(.twelveHour)
        let parts = date.timeParts(using: choice, base: locale, timeZone: .gmt)
        #expect(parts.period == nil)
        #expect(parts.time == date.timeText(using: choice, base: locale, timeZone: .gmt))
        #expect(parts.time.hasPrefix("오전"))
    }

    @Test func repeatedHourIsFormattedInTheSelectedTimeZone() throws {
        let zone = try #require(TimeZone(identifier: "America/New_York"))
        let first = try #require(ISO8601DateFormatter().date(from: "2026-11-01T05:30:00Z"))
        let second = first.addingTimeInterval(3600)
        let locale = Locale(identifier: "en_US")
        for date in [first, second] {
            let parts = date.timeParts(using: settings(.twelveHour), base: locale, timeZone: zone)
            #expect(parts.time == "1:30" && parts.period == "AM")
        }
        #expect(first.timeText(using: settings(.twentyFourHour), base: locale, timeZone: .gmt) == "05:30")
    }
}
