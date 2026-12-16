import Foundation
@testable import GlassWorkCore
import Testing

struct EndsInTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func event(
        _ id: String,
        from start: Double,
        to end: Double,
        allDay: Bool = false,
        declined: Bool = false
    ) -> AgendaEvent {
        AgendaEvent(
            id: id, title: id,
            start: now.addingTimeInterval(start), end: now.addingTimeInterval(end),
            isAllDay: allDay, isDeclined: declined
        )
    }

    @Test func stacksParallelEventsEndingSoonestFirst() {
        let state = EndsInState(events: [
            event("long", from: -600, to: 3000),
            event("short", from: -60, to: 600),
            event("later", from: 700, to: 900),
        ], at: now)

        #expect(state.current.map(\.id) == ["short", "long"])
        #expect(state.next?.id == "later")
    }

    @Test func skipsAllDayAndDeclinedByDefault() {
        let events = [event("day", from: -100, to: 100, allDay: true), event("no", from: -100, to: 100, declined: true)]
        #expect(EndsInState(events: events, at: now).current.isEmpty)
        #expect(EndsInState(events: events, at: now, includeAllDay: true).current.map(\.id) == ["day"])
    }

    @Test(arguments: [(600.0, EndsInUrgency.normal), (300.0, .soon), (60.0, .lastMinute)])
    func colorsTheLastMinutes(remaining: Double, expected: EndsInUrgency) {
        #expect(EndsInUrgency(remaining: remaining) == expected)
    }

    @Test func listsTimelineChangePoints() {
        let dates = EndsInState.changeDates(
            of: [event("a", from: -10, to: 20), event("b", from: 20, to: 40)],
            after: now
        )
        #expect(dates == [now.addingTimeInterval(20), now.addingTimeInterval(40)])
    }

    @Test func reportsProgress() {
        #expect(event("a", from: -50, to: 50).progress(at: now) == 0.5)
    }
}

struct CallLinkTests {
    @Test func findsAMeetingLink() {
        let url = CallLink.find(in: [nil, "Join: https://us02web.zoom.us/j/123 now"])
        #expect(url?.host() == "us02web.zoom.us")
    }

    @Test func ignoresOtherLinks() {
        #expect(CallLink.find(in: ["https://example.com/agenda"]) == nil)
    }

    @Test func ignoresLookalikeHostsAndOtherSchemes() throws {
        #expect(CallLink.find(in: ["https://evilzoom.us/j/1"]) == nil)
        #expect(CallLink.find(in: ["http://zoom.us/j/1"]) == nil)
        let verdicts = try [
            "ftp://zoom.us/j/1",
            "file://zoom.us/etc/hosts",
            "https://zoom.us/j/1",
            "https://MEET.google.com/abc",
        ]
        .map { try CallLink.isCall(#require(URL(string: $0))) }
        #expect(verdicts == [false, false, true, true])
    }
}

struct TodoFilterTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func filtersByDueAndFlag() {
        let items = [
            TodoItem(id: "old", title: "", listName: "", due: now.addingTimeInterval(-86400 * 2)),
            TodoItem(id: "today", title: "", listName: "", due: now),
            TodoItem(id: "flag", title: "", listName: "", isFlagged: true),
            TodoItem(id: "done", title: "", listName: "", due: now, isCompleted: true),
        ]
        #expect(TodoFilter.all.apply(to: items, now: now).count == 3)
        #expect(TodoFilter.overdue.apply(to: items, now: now).map(\.id) == ["old"])
        let counts = TodoFilter.counts(in: items, now: now)
        #expect(counts[.all] == 3 && counts[.today] == 1 && counts[.overdue] == 1 && counts[.flagged] == 1)
        #expect(TodoFilter.today.apply(to: items, now: now).map(\.id) == ["today"])
        #expect(TodoFilter.flagged.apply(to: items, now: now).map(\.id) == ["flag"])
    }
}

@Suite("Call starting")
struct CallStartingTests {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    private static let noon = Date(timeIntervalSince1970: 1_799_928_000)
    private static let link = URL(string: "https://zoom.us/j/1")

    private func sections(_ events: [AgendaEvent], now: Date) -> AgendaSections {
        AgendaSections(events: events, now: now, calendar: Self.calendar)
    }

    private func event(startingIn offset: TimeInterval, minutes: Double = 30, call: Bool = true) -> AgendaEvent {
        let start = Self.noon.addingTimeInterval(offset)
        return AgendaEvent(
            id: "e",
            title: "Sync",
            start: start,
            end: start.addingTimeInterval(minutes * 60),
            callURL: call ? Self.link : nil
        )
    }

    @Test(arguments: [-120.0, 0, 120, 300])
    func startsWithinTheWindow(offset: TimeInterval) {
        let found = CallStarting.entry(in: sections([event(startingIn: offset)], now: Self.noon), now: Self.noon)
        #expect(found?.event.id == "e")
    }

    @Test(arguments: [301.0, 3600, -601, -1500])
    func outsideTheWindow(offset: TimeInterval) {
        let found = CallStarting.entry(in: sections([event(startingIn: offset)], now: Self.noon), now: Self.noon)
        #expect(found == nil)
    }

    @Test
    func needsACallLink() {
        let found = CallStarting.entry(
            in: sections([event(startingIn: 60, call: false)], now: Self.noon),
            now: Self.noon
        )
        #expect(found == nil)
    }

    @Test
    func anEventThatIsOverIsNotACall() {
        let over = event(startingIn: -300, minutes: 2)
        #expect(CallStarting.entry(in: sections([over], now: Self.noon), now: Self.noon) == nil)
    }
}
