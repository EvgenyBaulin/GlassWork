import Foundation

/// A countdown timer. Running timers store their end, paused ones what was left.
public struct CountdownTimer: Codable, Sendable, Equatable, Identifiable {
    public var id = UUID()
    public var title: String
    public var duration: TimeInterval
    public var endDate: Date?
    public var pausedRemaining: TimeInterval?

    public init(title: String, duration: TimeInterval, start: Date) {
        self.title = title
        self.duration = duration
        endDate = start.addingTimeInterval(duration)
    }

    public var isPaused: Bool {
        pausedRemaining != nil
    }

    public func remaining(at date: Date) -> TimeInterval {
        if let pausedRemaining {
            return pausedRemaining
        }
        return max(endDate?.timeIntervalSince(date) ?? 0, 0)
    }

    public func isFinished(at date: Date) -> Bool {
        !isPaused && remaining(at: date) <= 0
    }

    public mutating func togglePause(at date: Date) {
        if let left = pausedRemaining {
            pausedRemaining = nil
            endDate = date.addingTimeInterval(left)
        } else {
            pausedRemaining = remaining(at: date)
            endDate = nil
        }
    }
}

/// A timer that ran out and waits to be dismissed.
public struct FinishedTimer: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var title: String
    public var duration: TimeInterval
    public var finishedAt: Date

    public init(_ timer: CountdownTimer, finishedAt: Date) {
        id = timer.id
        title = timer.title
        duration = timer.duration
        self.finishedAt = finishedAt
    }
}

/// How a counted-down date comes back.
public enum DateRepeat: String, Codable, Sendable, CaseIterable {
    case none, yearly, monthly
}

/// A date to count down to.
public struct ImportantDate: Codable, Sendable, Equatable, Identifiable {
    public var id = UUID()
    public var title: String
    public var date: Date
    public var repeats = DateRepeat.none
    /// When the date was put on the list, so a one-off date can show how much of the wait is behind.
    /// Nil for dates saved before this was kept.
    public var added: Date?

    public init(title: String, date: Date, repeats: DateRepeat = .none, added: Date? = nil) {
        self.title = title
        self.date = date
        self.repeats = repeats
        self.added = added
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, date, repeats, added
    }

    /// Saved data from before repetition existed has no `repeats`.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        title = try values.decode(String.self, forKey: .title)
        date = try values.decode(Date.self, forKey: .date)
        repeats = try values.decodeIfPresent(DateRepeat.self, forKey: .repeats) ?? .none
        added = try values.decodeIfPresent(Date.self, forKey: .added)
    }

    /// The date itself while it is still ahead (or does not repeat); otherwise its next yearly or monthly turn.
    public func nextOccurrence(from now: Date, calendar: Calendar = .current) -> Date {
        let today = calendar.startOfDay(for: now)
        guard repeats != .none, calendar.startOfDay(for: date) < today else { return date }
        var parts = calendar.dateComponents([.month, .day], from: date)
        if repeats == .monthly {
            parts.month = nil
        }
        let before = today.addingTimeInterval(-1)
        return calendar.nextDate(after: before, matching: parts, matchingPolicy: .nextTime) ?? date
    }

    /// Calendar days left to the next occurrence; today counts as zero.
    public func daysLeft(from now: Date, calendar: Calendar = .current) -> Int {
        calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: now),
            to: calendar.startOfDay(for: nextOccurrence(from: now, calendar: calendar))
        ).day ?? 0
    }

    /// How much of the wait is behind, 0 to 1: since the last turn for a repeating date, since it was added for
    /// a one-off one. Zero when that start is unknown; one once the date has come.
    public func elapsedShare(at now: Date, calendar: Calendar = .current) -> Double {
        let next = nextOccurrence(from: now, calendar: calendar)
        let start: Date? = switch repeats {
        case .none: added
        case .yearly: calendar.date(byAdding: .year, value: -1, to: next)
        case .monthly: calendar.date(byAdding: .month, value: -1, to: next)
        }
        guard next > now else { return 1 }
        guard let start, next > start else { return 0 }
        return min(max(now.timeIntervalSince(start) / next.timeIntervalSince(start), 0), 1)
    }
}

public struct Stopwatch: Codable, Sendable, Equatable {
    public var accumulated: TimeInterval = 0
    public var startedAt: Date?

    public init() {}

    public var isRunning: Bool {
        startedAt != nil
    }

    public func elapsed(at date: Date) -> TimeInterval {
        accumulated + (startedAt.map { date.timeIntervalSince($0) } ?? 0)
    }

    public mutating func toggle(at date: Date) {
        if let startedAt {
            accumulated += date.timeIntervalSince(startedAt)
            self.startedAt = nil
        } else {
            startedAt = date
        }
    }

    public mutating func reset() {
        self = Stopwatch()
    }
}

/// A place in the world clocks list.
public struct WorldCity: Codable, Sendable, Equatable, Identifiable {
    public var id: String {
        timeZone
    }

    public var name: String
    public var timeZone: String

    /// The city's zone. An identifier that is no longer known reads as the local zone.
    public var localOrZone: TimeZone {
        TimeZone(identifier: timeZone) ?? .current
    }

    /// Seconds the city is ahead of `reference`, negative when behind. Daylight saving counts, as of `date`.
    public func offset(from reference: TimeZone = .current, at date: Date) -> Int {
        localOrZone.secondsFromGMT(for: date) - reference.secondsFromGMT(for: date)
    }

    public init(name: String, timeZone: String) {
        self.name = name
        self.timeZone = timeZone
    }
}

/// Everything the small everyday modules keep. Shared with widgets through the App Group.
public struct EverydayData: Codable, Sendable, Equatable {
    public var note = ""
    /// Running and paused timers only.
    public var timers: [CountdownTimer] = []
    /// Timers that ran out, newest first, until dismissed. Saved data from before this existed has none.
    public var finishedTimers: [FinishedTimer] = []
    public static let finishedLimit = 10
    public var dates: [ImportantDate] = []
    public var stopwatch = Stopwatch()
    public var cities: [WorldCity] = []
    public var colors: [String] = []
    /// Optional so data saved before Pomodoro existed still decodes.
    public var pomodoro: PomodoroSession?

    public init() {}

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        note = try values.decode(String.self, forKey: .note)
        timers = try values.decode([CountdownTimer].self, forKey: .timers)
        finishedTimers = try values.decodeIfPresent([FinishedTimer].self, forKey: .finishedTimers) ?? []
        dates = try values.decode([ImportantDate].self, forKey: .dates)
        stopwatch = try values.decode(Stopwatch.self, forKey: .stopwatch)
        cities = try values.decode([WorldCity].self, forKey: .cities)
        colors = try values.decode([String].self, forKey: .colors)
        pomodoro = try values.decodeIfPresent(PomodoroSession.self, forKey: .pomodoro)
    }

    public static let key = "everyday"
    public static let colorLimit = 12

    public mutating func addColor(_ hex: String, limit: Int = EverydayData.colorLimit) {
        colors.removeAll { $0 == hex }
        colors.insert(hex, at: 0)
        colors = Array(colors.prefix(limit))
    }

    /// Moves a city one place up (`-1`) or down (`1`). The first city is the one the menu bar shows.
    public mutating func moveCity(_ id: WorldCity.ID, by step: Int) {
        guard let index = cities.firstIndex(where: { $0.id == id }) else { return }
        let target = index + step
        guard cities.indices.contains(target) else { return }
        cities.insert(cities.remove(at: index), at: target)
    }

    /// Soonest first; dates already gone stay at the end.
    public func sortedDates(from now: Date) -> [ImportantDate] {
        dates.sorted { lhs, rhs in
            let left = lhs.daysLeft(from: now)
            let right = rhs.daysLeft(from: now)
            if (left < 0) != (right < 0) {
                return left >= 0
            }
            return left < right
        }
    }
}

public extension TimeInterval {
    /// "12:30" or "1:02:03".
    var clockText: String {
        let total = Int(rounded(.up))
        let hours = total / 3600
        let minutes = total % 3600 / 60
        let seconds = total % 60
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, seconds)
            : String(format: "%d:%02d", minutes, seconds)
    }
}
