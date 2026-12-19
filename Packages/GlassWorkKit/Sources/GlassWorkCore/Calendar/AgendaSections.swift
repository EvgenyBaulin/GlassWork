import Foundation

/// One event as it sits in a day of the agenda.
public struct AgendaEntry: Equatable, Sendable, Identifiable {
    public var event: AgendaEvent
    /// Over already. Only today's events can be, and all-day events never are.
    public var isPast: Bool
    /// The event to look at: the one in progress, or else the next to start. At most one entry in a whole agenda.
    public var isNext: Bool
    public var isInProgress: Bool
    /// The event began on an earlier day.
    public var continuesFromEarlierDay: Bool
    /// The event is over before this day does.
    public var endsThisDay: Bool

    public var id: String {
        event.id
    }

    /// What a click on the row opens: the call link, unless the event is over.
    public var joinURL: URL? {
        isPast ? nil : event.callURL
    }

    /// Shown as "All day" rather than at a time: all-day events and the middle days of long ones.
    public var isUntimed: Bool {
        event.isAllDay || (continuesFromEarlierDay && !endsThisDay)
    }
}

/// One calendar day of events, in the order they are shown.
public struct AgendaDay: Equatable, Sendable, Identifiable {
    /// The start of the day.
    public var start: Date
    /// 0 for today, 1 for tomorrow.
    public var offset: Int
    public var entries: [AgendaEntry]

    public var id: Date {
        start
    }

    /// Timed events that have not ended, in order. All-day events do not count: they are not "next".
    public var remaining: [AgendaEntry] {
        entries.filter { !$0.isPast && !$0.event.isAllDay }
    }

    /// At most `rows` entries, keeping what is still to come. Events that have ended are the first to go.
    public func windowed(rows: Int) -> AgendaDay {
        var day = self
        let rows = max(rows, 0)
        guard entries.count > rows else { return day }
        let firstActive = entries.firstIndex { !$0.isPast } ?? entries.count
        let first = min(firstActive, entries.count - rows)
        day.entries = Array(entries[first ..< first + rows])
        return day
    }
}

/// The events of a few days grouped by calendar day, for the Up Next widget. Pure: `now`, the calendar and its
/// time zone are the only inputs, so every edge (midnight, daylight saving, week start) can be tested.
public struct AgendaSections: Equatable, Sendable {
    public var today: AgendaDay
    public var tomorrow: AgendaDay
    /// The days after today that have events, soonest first. Tomorrow is the first when it has any.
    public var following: [AgendaDay]
    /// Events in the week after this one. Weeks start on the calendar's first weekday.
    public var nextWeekCount: Int

    /// `horizon` is how many days after today are looked at for `following`.
    public init(events: [AgendaEvent], now: Date, calendar: Calendar, horizon: Int = 7, includeDeclined: Bool = false) {
        let usable = includeDeclined ? events : events.filter { !$0.isDeclined }
        let todayStart = calendar.startOfDay(for: now)
        let days = (0 ... max(horizon, 1)).compactMap { offset in
            Self.day(offset: offset, from: todayStart, events: usable, now: now, calendar: calendar)
        }
        var today = days.first ?? AgendaDay(start: todayStart, offset: 0, entries: [])
        let tomorrow = days.dropFirst().first ?? AgendaDay(
            start: calendar.date(byAdding: .day, value: 1, to: todayStart) ?? todayStart,
            offset: 1,
            entries: []
        )
        Self.markNext(in: &today)
        self.today = today
        self.tomorrow = tomorrow
        following = days.dropFirst().filter { !$0.entries.isEmpty }
        nextWeekCount = Self.nextWeekCount(of: usable, now: now, calendar: calendar)
    }

    /// The days that fit in `height`: today first, then the following days that have room for a heading and a row.
    /// One row is kept for the following days when there are any. Only whole rows are kept, and a heading only with
    /// a row under it, so `height(of:rowHeight:headingHeight:)` of the result never exceeds `height`. When not even
    /// one row fits, nothing is shown.
    public func fitted(height: Double, rowHeight: Double, headingHeight: Double) -> [AgendaDay] {
        guard rowHeight > 0, height >= rowHeight else { return [] }
        let reserve = following.isEmpty ? 0 : headingHeight + rowHeight
        let rowsWithReserve = Int(((height - reserve) / rowHeight).rounded(.down))
        let todayRows = rowsWithReserve >= 1 ? rowsWithReserve : Int((height / rowHeight).rounded(.down))
        let shownToday = today.windowed(rows: todayRows)
        var used = Double(max(shownToday.entries.count, 1)) * rowHeight
        var days = [shownToday]
        for day in following {
            let room = height - used - headingHeight
            let rows = min(day.entries.count, Int(max(room, 0) / rowHeight))
            guard rows > 0 else { break }
            days.append(day.windowed(rows: rows))
            used += headingHeight + Double(rows) * rowHeight
        }
        return days
    }

    /// How tall `days` stand one under another as the widget draws them: a heading for every day after today, and
    /// a row for each entry, or one row for a day with none.
    public static func height(of days: [AgendaDay], rowHeight: Double, headingHeight: Double) -> Double {
        days.reduce(0) { total, day in
            total + (day.offset > 0 ? headingHeight : 0) + Double(max(day.entries.count, 1)) * rowHeight
        }
    }

    private static func day(
        offset: Int,
        from todayStart: Date,
        events: [AgendaEvent],
        now: Date,
        calendar: Calendar
    ) -> AgendaDay? {
        guard let start = calendar.date(byAdding: .day, value: offset, to: todayStart),
              let end = calendar.date(byAdding: .day, value: 1, to: start)
        else { return nil }
        let entries = events
            .filter { overlaps($0, start: start, end: end) }
            .sorted(by: order)
            .map { event in
                let isTimed = !event.isAllDay
                let inProgress = isTimed && event.start <= now && now < event.end
                return AgendaEntry(
                    event: event,
                    isPast: offset == 0 && isTimed && event.end <= now,
                    isNext: false,
                    isInProgress: offset == 0 && inProgress,
                    continuesFromEarlierDay: event.start < start,
                    endsThisDay: event.end <= end
                )
            }
        return AgendaDay(start: start, offset: offset, entries: entries)
    }

    /// An event belongs to every day it touches. One that ends exactly at midnight does not touch the next day,
    /// and one with no length belongs to the day it starts in.
    private static func overlaps(_ event: AgendaEvent, start: Date, end: Date) -> Bool {
        event.start < end && (event.end > start || event.start >= start)
    }

    /// All-day events first, then by start, end and title.
    private static func order(_ lhs: AgendaEvent, _ rhs: AgendaEvent) -> Bool {
        if lhs.isAllDay != rhs.isAllDay { return lhs.isAllDay }
        if lhs.start != rhs.start { return lhs.start < rhs.start }
        if lhs.end != rhs.end { return lhs.end < rhs.end }
        return (lhs.title, lhs.id) < (rhs.title, rhs.id)
    }

    private static func markNext(in today: inout AgendaDay) {
        let timed = today.entries.indices.filter { !today.entries[$0].event.isAllDay && !today.entries[$0].isPast }
        let current = timed.first { today.entries[$0].isInProgress }
        guard let index = current ?? timed.first else { return }
        today.entries[index].isNext = true
    }

    private static func nextWeekCount(of events: [AgendaEvent], now: Date, calendar: Calendar) -> Int {
        guard let thisWeek = calendar.dateInterval(of: .weekOfYear, for: now),
              let end = calendar.date(byAdding: .weekOfYear, value: 1, to: thisWeek.end)
        else { return 0 }
        return events.count { overlaps($0, start: thisWeek.end, end: end) }
    }
}

/// A span in hours and minutes, rounded up so a countdown never reads zero before it is over.
public struct AgendaDuration: Equatable, Sendable {
    public var hours: Int
    public var minutes: Int

    public init(_ interval: TimeInterval) {
        let total = max(Int((interval / 60).rounded(.up)), 1)
        hours = total / 60
        minutes = total % 60
    }
}
