import Foundation

/// Which calendars feed the panels, the menu bar, the Dock and the widgets.
public struct CalendarOptions: Codable, Sendable, Equatable {
    public var skipsAllDay = true
    public var hidesDeclined = true
    public var hidesTentative = false
    public var hidesSpecialCalendars = false
    public var windowHours = 4
    public var showsLocation = true
    public var showsCallLink = true
    /// Nil until the first choice: everything shows except birthdays, which are not meetings.
    private var hidden: Set<String>?

    public init() {}

    public init(options: [String: String]) {
        skipsAllDay = options.flag(ItemOption.skipsAllDay, default: true)
        hidesDeclined = options.flag("hideDeclined", default: true)
        hidesTentative = options.flag("hideTentative", default: false)
        hidesSpecialCalendars = options.flag("hideSpecialCalendars", default: false)
        windowHours = options.number(ItemOption.calendarWindowHours, default: 4)
        showsLocation = options.flag("showLocation", default: true)
        showsCallLink = options.flag("showCallLink", default: true)
        hidden = options[ItemOption.hiddenCalendars].map { text in
            Set(text.split(separator: ",").map(String.init))
        }
    }

    public func shows(_ calendar: CalendarChoice) -> Bool {
        guard !hidesSpecialCalendars || (!calendar.isBirthdays && !calendar.isHolidays) else { return false }
        return hidden.map { !$0.contains(calendar.id) } ?? !calendar.isBirthdays
    }

    /// One projection shared by app surfaces and the App Group snapshot.
    public func apply(to events: [AgendaEvent], at now: Date, limitsTime: Bool = true) -> [AgendaEvent] {
        events.filter { event in
            (!limitsTime || (event.end > now
                    && (windowHours == 0 || event.start <= now.addingTimeInterval(Double(windowHours) * 3600))))
                && (!skipsAllDay || !event.isAllDay)
                && (!hidesDeclined || !event.isDeclined)
                && (!hidesTentative || event.isTentative != true)
                && (!hidesSpecialCalendars || (event.isSpecialCalendar != true))
                && !(event.calendarID.map { hidden?.contains($0) ?? false } ?? false)
        }.map { event in
            var visible = event
            if !showsLocation { visible.location = nil }
            if !showsCallLink { visible.callURL = nil }
            return visible
        }
    }

    /// Month markers retain content and membership filters across the entire requested month.
    public func monthEvents(_ events: [AgendaEvent], at now: Date) -> [AgendaEvent] {
        apply(to: events, at: now, limitsTime: false)
    }

    /// An instance replaces calendar membership while inheriting all other global filters.
    public func selecting(_ identifiers: Set<String>, among calendars: [CalendarChoice]) -> Self {
        var result = self
        result.hidden = Set(calendars.map(\.id)).subtracting(identifiers)
        return result
    }

    /// The stored value after one row changes. The first choice also records the others as they look now.
    public func stored(after calendar: CalendarChoice, isShown: Bool, among all: [CalendarChoice]) -> String {
        var names = hidden ?? Set(all.filter { !shows($0) }.map(\.id))
        if isShown {
            names.remove(calendar.id)
        } else {
            names.insert(calendar.id)
        }
        return names.sorted().joined(separator: ",")
    }
}
