import Foundation
@testable import GlassWorkCore
import Testing

struct TimestampEdgeTests {
    @Test func fractionalYearBoundariesUseTheContainingSecond() {
        let lower = Double(TimestampTool.secondsRange.lowerBound)
        let upper = Double(TimestampTool.secondsRange.upperBound)
        #expect(TimestampTool.isInRange(Date(timeIntervalSince1970: lower)))
        #expect(!TimestampTool.isInRange(Date(timeIntervalSince1970: lower - 0.5)))
        #expect(TimestampTool.isInRange(Date(timeIntervalSince1970: upper + 0.5)))
        #expect(!TimestampTool.isInRange(Date(timeIntervalSince1970: upper + 1)))
        #expect(TimestampTool.date(fromNumber: Int64.min) == nil)
        #expect(TimestampTool.date(fromNumber: Int64.max) == nil)
    }

    @Test func millisecondsAreDetectedAtTheMagnitudeThreshold() throws {
        let before = try #require(TimestampTool.parse("99999999999", timeZone: .gmt))
        let after = try #require(TimestampTool.parse("100000000000", timeZone: .gmt))
        #expect(TimestampTool.unixSeconds(before) == 99_999_999_999)
        #expect(TimestampTool.unixSeconds(after) == 100_000_000)
        let negative = try #require(TimestampTool.parse("-100000000000", timeZone: .gmt))
        #expect(TimestampTool.unixSeconds(negative) == -100_000_000)
        let fraction = Date(timeIntervalSince1970: -0.25)
        #expect(TimestampTool.unixSeconds(fraction) == -1)
        #expect(TimestampTool.milliseconds(fraction) == -250)
    }

    @Test func explicitOffsetWinsOverTheFallbackTimeZone() throws {
        let zone = try #require(TimeZone(secondsFromGMT: -7 * 3600))
        let date = try #require(TimestampTool.parse("1970-01-01T05:30:00+05:30", timeZone: zone))
        #expect(date == Date(timeIntervalSince1970: 0))
        #expect(TimestampTool.parse(" \n\t ", timeZone: zone) == nil)
        #expect(TimestampTool.parse("1970-01-01T00:00:00+99:99", timeZone: zone) == nil)
    }

    @Test func impossibleISOCalendarDateIsRejected() {
        #expect(TimestampTool.parse("2026-02-30T12:00:00Z", timeZone: .gmt) == nil)
        #expect(TimestampTool.parse("2026-13-01T12:00:00Z", timeZone: .gmt) == nil)
        #expect(TimestampTool.parse("2026-01-01T24:00:00Z", timeZone: .gmt) == nil)
        #expect(TimestampTool.parse("2026-01-01T12:60:00+01:00", timeZone: .gmt) == nil)
    }

    @Test(arguments: [
        "2028-02-29T12:00:00Z", "2026-02-28T23:59:59.5Z", "2026-06-01T12:00:00+14:00", "2026-06-01T12:00:00-12:00",
    ])
    func realDatesWithAZoneStillRead(text: String) {
        #expect(TimestampTool.parse(text, timeZone: .gmt) != nil)
    }
}
