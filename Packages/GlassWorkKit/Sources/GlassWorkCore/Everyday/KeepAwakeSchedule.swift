import Foundation

/// The hours of chosen weekdays during which Keep Awake turns on by itself.
public struct KeepAwakeSchedule: Sendable, Equatable {
    /// Hours of the day, 0 to 23. Equal hours mean the whole day; an end before the start runs into the next day.
    public var startHour = 9
    public var endHour = 18
    /// `Calendar` weekdays, 1 is Sunday. A run over midnight belongs to the day it starts on.
    public var days: Set<Int> = [2, 3, 4, 5, 6]

    public init(startHour: Int = 9, endHour: Int = 18, days: Set<Int> = [2, 3, 4, 5, 6]) {
        self.startHour = startHour
        self.endHour = endHour
        self.days = days
    }

    public init(options: [String: String]) {
        startHour = min(max(options.number("scheduleFrom", default: 9), 0), 23)
        endHour = min(max(options.number("scheduleTo", default: 18), 0), 23)
        if let text = options["scheduleDays"] {
            days = Set(text.split(separator: ",").compactMap { Int($0) }.filter { (1 ... 7).contains($0) })
        }
    }

    public var storedDays: String {
        days.sorted().map(String.init).joined(separator: ",")
    }

    public func contains(_ date: Date, calendar: Calendar = .current) -> Bool {
        let hour = calendar.component(.hour, from: date)
        let today = calendar.component(.weekday, from: date)
        if startHour < endHour {
            return days.contains(today) && hour >= startHour && hour < endHour
        }
        if startHour == endHour {
            return days.contains(today)
        }
        let yesterday = today == 1 ? 7 : today - 1
        return (days.contains(today) && hour >= startHour) || (days.contains(yesterday) && hour < endHour)
    }
}
