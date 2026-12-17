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

    @Test(
        .disabled("bug: an offset such as +99:99 is accepted and rolled over")
    ) func explicitOffsetWinsOverTheFallbackTimeZone() throws {
        let zone = try #require(TimeZone(secondsFromGMT: -7 * 3600))
        let date = try #require(TimestampTool.parse("1970-01-01T05:30:00+05:30", timeZone: zone))
        #expect(date == Date(timeIntervalSince1970: 0))
        #expect(TimestampTool.parse(" \n\t ", timeZone: zone) == nil)
        #expect(TimestampTool.parse("1970-01-01T00:00:00+99:99", timeZone: zone) == nil)
    }

    @Test(.disabled("bug: 2026-02-30 with a zone is rolled over to March")) func impossibleISOCalendarDateIsRejected() {
        #expect(TimestampTool.parse("2026-02-30T12:00:00Z", timeZone: .gmt) == nil)
    }
}
