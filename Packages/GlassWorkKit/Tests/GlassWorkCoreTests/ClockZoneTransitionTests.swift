import Foundation
@testable import GlassWorkCore
import Testing

struct ClockZoneTransitionTests {
    @Test(arguments: [(0, "12:00", "AM"), (11, "11:00", "AM"), (12, "12:00", "PM"), (23, "11:00", "PM")])
    func midnightAndNoonInBothHourFormats(hour: Int, twelveHour: String, period: String) {
        let date = Date(timeIntervalSince1970: Double(hour * 3600))
        var regional = RegionalSettings()
        regional.timeFormat = .twentyFourHour
        let text = date.timeText(using: regional, base: Locale(identifier: "en_US"), timeZone: .gmt)
        #expect(text == String(format: "%02d:00", hour))
        regional.timeFormat = .twelveHour
        let twelve = date.timeText(using: regional, base: Locale(identifier: "en_US"), timeZone: .gmt)
        #expect(twelve.contains(twelveHour))
        #expect(twelve.uppercased().contains(period))
    }

    @Test(arguments: [
        ("2026-03-08T06:59:00Z", "America/New_York", 1, 59, -5.0),
        ("2026-03-08T07:00:00Z", "America/New_York", 3, 0, -4.0),
        ("2026-11-01T05:30:00Z", "America/New_York", 1, 30, -4.0),
        ("2026-11-01T06:30:00Z", "America/New_York", 1, 30, -5.0),
        ("2026-03-29T00:59:00Z", "Europe/Berlin", 1, 59, 1.0),
        ("2026-03-29T01:00:00Z", "Europe/Berlin", 3, 0, 2.0),
        ("2026-01-01T00:00:00Z", "Asia/Kathmandu", 5, 45, 5.75),
        ("2026-01-01T00:00:00Z", "Pacific/Kiritimati", 14, 0, 14.0),
    ])
    func zoneTransitions(iso: String, zone: String, hour: Int, minute: Int, offset: Double) throws {
        let date = try #require(ISO8601DateFormatter().date(from: iso))
        let timeZone = try #require(TimeZone(identifier: zone))
        let clock = ClockTime(date: date, timeZone: timeZone, reference: .gmt)
        #expect(clock.hour == hour)
        #expect(clock.minute == minute)
        #expect(clock.hoursFromReference == offset)
    }

    @Test(arguments: [-12, -8, 0, 5, 14], [0, 23])
    func midnightChangesCalendarDay(offset: Int, utcHour: Int) throws {
        let zone = try #require(TimeZone(secondsFromGMT: offset * 3600))
        let clock = ClockTime(
            date: Date(timeIntervalSince1970: Double(utcHour * 3600)),
            timeZone: zone,
            reference: .gmt
        )
        let local = utcHour + offset
        #expect(clock.hour == (local + 24) % 24)
        #expect(clock.dayOffset == (local < 0 ? -1 : (local >= 24 ? 1 : 0)))
    }

    @Test(arguments: ["America/New_York", "Europe/Berlin"], ["2026-03-09T12:00:00Z", "2026-11-02T12:00:00Z"])
    func backupDaysUseCalendarDaysAcrossClockChanges(zone: String, iso: String) throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: zone))
        let now = try #require(ISO8601DateFormatter().date(from: iso))
        let yesterday = try #require(calendar.date(byAdding: .day, value: -1, to: now))
        let status = TimeMachineStatus(state: .idle, lastBackup: yesterday, backups: [yesterday])
        let days = status.days(3, at: now, calendar: calendar)
        #expect(days.map(\.backedUp) == [false, true, false])
        #expect(days.map { calendar.component(.hour, from: $0.date) } == [0, 0, 0])
        #expect(days.last?.date == calendar.startOfDay(for: now))
    }
}
