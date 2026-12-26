import Foundation
@testable import GlassWorkCore
import Testing

struct KeepAwakeCustomLengthTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return calendar
    }

    private func date(_ day: Int, _ hour: Int, _ minute: Int, second: Int = 0) throws -> Date {
        try #require(calendar.date(from: DateComponents(
            year: 2027, month: 3, day: day, hour: hour, minute: minute, second: second
        )))
    }

    @Test(arguments: [(0, 1, 1), (1, 30, 90), (24, 0, 1440)])
    func hoursAndMinutesMakeOneLength(hours: Int, minutes: Int, total: Int) {
        #expect(KeepAwakeRule.customMinutes(hours: hours, minutes: minutes) == total)
    }

    @Test(arguments: [(0, 0), (24, 1), (25, 0)])
    func aLengthOutOfBoundsIsRefused(hours: Int, minutes: Int) {
        #expect(KeepAwakeRule.customMinutes(hours: hours, minutes: minutes) == nil)
    }

    @Test func aLaterTimeIsToday() throws {
        let now = try date(10, 14, 0)
        let end = KeepAwakeRule.nextClockTime(hour: 15, minute: 30, after: now, calendar: calendar)
        #expect(try end == date(10, 15, 30))
        #expect(try KeepAwakeRule.minutes(until: #require(end), from: now) == 90)
    }

    @Test func anEarlierTimeWrapsPastMidnight() throws {
        let now = try date(10, 23, 30)
        let end = KeepAwakeRule.nextClockTime(hour: 1, minute: 0, after: now, calendar: calendar)
        #expect(try end == date(11, 1, 0))
        #expect(try KeepAwakeRule.minutes(until: #require(end), from: now) == 90)
    }

    @Test func thisVeryMinuteIsADayFromNow() throws {
        let now = try date(10, 14, 0, second: 20)
        let end = try #require(KeepAwakeRule.nextClockTime(hour: 14, minute: 0, after: now, calendar: calendar))
        #expect(try end == date(11, 14, 0))
        #expect(KeepAwakeRule.minutes(until: end, from: now) == 1440)
    }

    @Test func secondsRoundUpSoItNeverEndsEarly() throws {
        #expect(try KeepAwakeRule.minutes(until: date(10, 15, 0), from: date(10, 14, 0, second: 40)) == 60)
    }

    @Test func theLongerDayOfAClockChangeIsStillADayAtMost() throws {
        let now = try date(10, 14, 0)
        #expect(KeepAwakeRule.minutes(until: now.addingTimeInterval(25 * 3600), from: now) == 1440)
    }
}
