import Foundation

/// When a call is about to begin or has just begun, which the Up Next widget gives its whole space to.
public enum CallStarting {
    /// How long before the start a call counts as starting.
    public static let lead: TimeInterval = CalendarItem.callLead
    /// How long after the start it still does: a late joiner needs the button more than the agenda.
    public static let grace: TimeInterval = 600

    /// The event to look at, when it has a call link and starts within `lead` or began less than `grace` ago.
    public static func entry(in sections: AgendaSections, now: Date) -> AgendaEntry? {
        guard let entry = sections.today.entries.first(where: \.isNext),
              entry.event.callURL != nil,
              !entry.event.isAllDay
        else { return nil }
        let untilStart = entry.event.start.timeIntervalSince(now)
        return untilStart <= lead && -untilStart <= grace ? entry : nil
    }
}
