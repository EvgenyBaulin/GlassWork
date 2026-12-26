import Foundation

/// A length of Keep Awake picked by hand: as hours and minutes, or as the clock time to stay on until.
public extension KeepAwakeRule {
    /// Nil outside one minute to a day.
    static func customMinutes(hours: Int, minutes: Int) -> Int? {
        let total = hours * 60 + minutes
        return (1 ... longestMinutes).contains(total) ? total : nil
    }

    /// The next time the clock shows `hour:minute`: later today, otherwise tomorrow.
    static func nextClockTime(hour: Int, minute: Int, after date: Date, calendar: Calendar = .current) -> Date? {
        calendar.nextDate(
            after: date, matching: DateComponents(hour: hour, minute: minute), matchingPolicy: .nextTime
        )
    }

    /// Whole minutes until that time, rounded up so that it never ends before it. A day at most, also on the longer
    /// day when clocks go back.
    static func minutes(until end: Date, from date: Date) -> Int {
        min(max(Int((end.timeIntervalSince(date) / 60).rounded(.up)), 1), longestMinutes)
    }
}
