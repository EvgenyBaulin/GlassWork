import Foundation
@testable import GlassWorkCore
import Testing

struct AgendaSectionsTests {
    /// Monday 2 November 2026, 16:21 in Moscow, which has no daylight saving.
    private static func calendar(_ zone: String = "Europe/Moscow", firstWeekday: Int = 2) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone) ?? .gmt
        calendar.firstWeekday = firstWeekday
        return calendar
    }

    private let calendar = Self.calendar()

    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0, month: Int = 11, calendar: Calendar? = nil) -> Date {
        let parts = DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute)
        return (calendar ?? self.calendar).date(from: parts) ?? .distantPast
    }

    private func event(
        _ id: String,
        _ start: Date,
        _ end: Date,
        allDay: Bool = false,
        declined: Bool = false
    ) -> AgendaEvent {
        AgendaEvent(id: id, title: id, start: start, end: end, isAllDay: allDay, isDeclined: declined)
    }

    private func sections(_ events: [AgendaEvent], now: Date? = nil, calendar: Calendar? = nil) -> AgendaSections {
        AgendaSections(events: events, now: now ?? date(2, 16, 21), calendar: calendar ?? self.calendar)
    }

    @Test func emptyInputGivesEmptyDays() {
        let result = sections([])
        #expect(result.today.entries.isEmpty)
        #expect(result.tomorrow.entries.isEmpty)
        #expect(result.following.isEmpty)
        #expect(result.nextWeekCount == 0)
        #expect(result.today.offset == 0)
        #expect(result.tomorrow.offset == 1)
        #expect(result.tomorrow.start == date(3, 0))
    }

    @Test func marksPastAndNextToday() {
        let result = sections([
            event("a", date(2, 9, 30), date(2, 10)),
            event("b", date(2, 12, 30), date(2, 13)),
            event("c", date(2, 18, 30), date(2, 19, 30)),
            event("d", date(2, 19, 45), date(2, 20, 15)),
        ])
        #expect(result.today.entries.map(\.isPast) == [true, true, false, false])
        #expect(result.today.entries.map(\.isNext) == [false, false, true, false])
        #expect(result.today.remaining.map(\.id) == ["c", "d"])
    }

    @Test func anEventInProgressIsTheOneToLookAt() {
        let result = sections([
            event("now", date(2, 16), date(2, 17)),
            event("later", date(2, 18), date(2, 19)),
        ])
        #expect(result.today.entries.map(\.isInProgress) == [true, false])
        #expect(result.today.entries.map(\.isNext) == [true, false])
        #expect(result.today.entries.map(\.isPast) == [false, false])
    }

    @Test func anEventEndingNowIsPastAndOneStartingNowIsInProgress() {
        let now = date(2, 16, 21)
        let result = sections([event("ended", date(2, 15), now), event("starts", now, date(2, 17))], now: now)
        #expect(result.today.entries.map(\.id) == ["ended", "starts"])
        #expect(result.today.entries.map(\.isPast) == [true, false])
        #expect(result.today.entries[1].isInProgress)
    }

    @Test func nothingIsNextOnceTheLastEventOfTheDayHasPassed() {
        let result = sections([
            event("a", date(2, 9), date(2, 10)),
            event("b", date(2, 14), date(2, 15)),
            event("tomorrow", date(3, 9), date(3, 10)),
        ])
        #expect(result.today.entries.allSatisfy { $0.isPast })
        #expect(result.today.entries.allSatisfy { !$0.isNext })
        #expect(result.today.remaining.isEmpty)
        #expect(result.tomorrow.entries.map(\.id) == ["tomorrow"])
        #expect(result.tomorrow.entries.allSatisfy { !$0.isPast && !$0.isNext })
    }

    @Test func noEventsTodayStillListsTheDaysAfter() {
        let result = sections([event("t", date(3, 9), date(3, 10)), event("w", date(4, 9), date(4, 10))])
        #expect(result.today.entries.isEmpty)
        #expect(result.following.map(\.offset) == [1, 2])
        #expect(result.following.map { $0.entries.map(\.id) } == [["t"], ["w"]])
    }

    @Test func followingDaysSkipEmptyOnes() {
        let result = sections([event("w", date(4, 9), date(4, 10))])
        #expect(result.tomorrow.entries.isEmpty)
        #expect(result.following.map(\.offset) == [2])
    }

    @Test func aTimedEventAcrossMidnightBelongsToBothDays() throws {
        let result = sections([event("late", date(2, 23), date(3, 1))])
        let today = try #require(result.today.entries.first)
        let tomorrow = try #require(result.tomorrow.entries.first)
        #expect(!today.continuesFromEarlierDay)
        #expect(!today.endsThisDay)
        #expect(!today.isUntimed)
        #expect(tomorrow.continuesFromEarlierDay)
        #expect(tomorrow.endsThisDay)
        #expect(!tomorrow.isUntimed)
    }

    @Test func anEventEndingAtMidnightStaysInItsDay() {
        let result = sections([event("evening", date(2, 22), date(3, 0))])
        #expect(result.today.entries.count == 1)
        #expect(result.tomorrow.entries.isEmpty)
    }

    @Test func anEventWithNoLengthBelongsToItsStartDay() {
        let result = sections([event("flag", date(3, 0), date(3, 0))])
        #expect(result.today.entries.isEmpty)
        #expect(result.tomorrow.entries.map(\.id) == ["flag"])
    }

    @Test func allDayEventsComeFirstAndAreNeverPastOrNext() {
        let result = sections([
            event("meeting", date(2, 18), date(2, 19)),
            event("holiday", date(2, 0), date(3, 0), allDay: true),
        ])
        #expect(result.today.entries.map(\.id) == ["holiday", "meeting"])
        #expect(result.today.entries.map(\.isNext) == [false, true])
        #expect(result.today.entries[0].isUntimed)
        #expect(result.today.remaining.map(\.id) == ["meeting"])
    }

    @Test func anAllDayEventStaysUnPastLateInTheDay() {
        let result = sections([event("holiday", date(2, 0), date(2, 23, 59), allDay: true)], now: date(2, 23, 30))
        #expect(result.today.entries.map(\.isPast) == [false])
    }

    @Test func aMultiDayEventShowsOnEveryDayItCovers() {
        let result = sections([event("trip", date(2, 20), date(5, 10))])
        #expect(result.today.entries.count == 1)
        #expect(result.following.map(\.offset) == [1, 2, 3])
        let middle = result.following[0].entries[0]
        #expect(middle.continuesFromEarlierDay && !middle.endsThisDay && middle.isUntimed)
        let last = result.following[2].entries[0]
        #expect(last.continuesFromEarlierDay && last.endsThisDay && !last.isUntimed)
    }

    @Test func declinedEventsAreLeftOut() {
        let result = sections([event("no", date(2, 18), date(2, 19), declined: true)])
        #expect(result.today.entries.isEmpty)
        #expect(result.nextWeekCount == 0)
    }

    @Test func sortsByStartThenEndThenTitle() {
        let result = sections([
            event("c", date(2, 18), date(2, 20)),
            event("b", date(2, 18), date(2, 19)),
            event("a", date(2, 17), date(2, 21)),
        ])
        #expect(result.today.entries.map(\.id) == ["a", "b", "c"])
    }

    @Test func daysFollowTheCalendarTimeZone() {
        let moscow = Self.calendar("Europe/Moscow")
        let tokyo = Self.calendar("Asia/Tokyo")
        // 20:00 in Moscow is already 02:00 the next day in Tokyo, and 10:00 tomorrow in Moscow is 16:00 in Tokyo.
        let now = date(2, 20, calendar: moscow)
        let events = [event("e", date(3, 10, calendar: moscow), date(3, 11, calendar: moscow))]
        #expect(sections(events, now: now, calendar: moscow).today.entries.isEmpty)
        #expect(sections(events, now: now, calendar: moscow).tomorrow.entries.map(\.id) == ["e"])
        #expect(sections(events, now: now, calendar: tokyo).today.entries.map(\.id) == ["e"])
        #expect(sections(events, now: now, calendar: tokyo).tomorrow.entries.isEmpty)
    }

    @Test func theDayWhenClocksGoBackStillHasTwoDaysAroundIt() {
        // New York ends daylight saving on 1 November 2026: that day has 25 hours.
        let york = Self.calendar("America/New_York")
        let now = date(1, 12, calendar: york)
        let events = [
            event("late", date(1, 23, 30, calendar: york), date(2, 0, 30, calendar: york)),
            event("next", date(2, 9, calendar: york), date(2, 10, calendar: york)),
        ]
        let result = sections(events, now: now, calendar: york)
        #expect(result.today.entries.map(\.id) == ["late"])
        #expect(result.tomorrow.entries.map(\.id) == ["late", "next"])
        #expect(result.tomorrow.start == date(2, 0, calendar: york))
        #expect(result.tomorrow.start.timeIntervalSince(result.today.start) == 25 * 3600)
    }

    @Test func theDayWhenClocksGoForwardIsStillOneDay() {
        // New York starts daylight saving on 8 March 2026: that day has 23 hours.
        let york = Self.calendar("America/New_York")
        let now = date(8, 12, month: 3, calendar: york)
        let events = [event("e", date(8, 22, month: 3, calendar: york), date(8, 23, month: 3, calendar: york))]
        let result = sections(events, now: now, calendar: york)
        #expect(result.today.entries.map(\.id) == ["e"])
        #expect(result.tomorrow.entries.isEmpty)
        #expect(result.tomorrow.start.timeIntervalSince(result.today.start) == 23 * 3600)
    }

    @Test func countsTheWeekAfterThisOneFromMonday() {
        // Monday 2 November: this week ends on Sunday 8, next week is 9 to 15.
        let events = [
            event("this", date(8, 23), date(8, 23, 30)),
            event("mon", date(9, 0), date(9, 1)),
            event("sun", date(15, 22), date(15, 23)),
            event("after", date(16, 0), date(16, 1)),
            event("spans", date(14, 12), date(17, 12)),
        ]
        #expect(sections(events).nextWeekCount == 3)
    }

    @Test func nextWeekFollowsTheUsersFirstWeekday() {
        // With Sunday first, Monday 2 November sits in the week of 1 to 7, so next week is 8 to 14.
        // With Monday first it is the week of 2 to 8, and next week is 9 to 15.
        let sunday = Self.calendar(firstWeekday: 1)
        let events = [
            event("sun8", date(8, 10), date(8, 11)),
            event("sun8 again", date(8, 12), date(8, 13)),
            event("sun15", date(15, 10), date(15, 11)),
        ]
        #expect(sections(events, calendar: sunday).nextWeekCount == 2)
        #expect(sections(events).nextWeekCount == 1)
    }

    @Test func onTheFirstDayOfTheWeekTheNextWeekStartsAWeekAway() {
        let events = [event("e", date(9, 10), date(9, 11)), event("far", date(16, 10), date(16, 11))]
        #expect(sections(events, now: date(2, 8)).nextWeekCount == 1)
        #expect(sections(events, now: date(8, 22)).nextWeekCount == 1)
        #expect(sections(events, now: date(9, 8)).nextWeekCount == 1)
    }

    @Test func fitsTheLargeWidget() {
        let events = (0 ..< 8).map { index in
            event("t\(index)", date(2, 8 + index * 2), date(2, 9 + index * 2))
        } + [event("tomorrow", date(3, 9), date(3, 10))]
        let result = sections(events, now: date(2, 16, 21))
        let days = result.fitted(height: 310, rowHeight: 46, headingHeight: 34)
        #expect(days.count == 2)
        // The past events go first, so what is still to come stays.
        #expect(days[0].entries.count == 5)
        #expect(days[0].entries.last?.id == "t7")
        #expect(days[1].entries.map(\.id) == ["tomorrow"])
    }

    @Test func keepsTheUpcomingEventsWhenTheyDoNotFit() throws {
        let events = (0 ..< 10).map { event("e\($0)", date(2, 10 + $0), date(2, 10 + $0, 30)) }
        let result = sections(events, now: date(2, 12, 15))
        let shown = result.today.windowed(rows: 4)
        #expect(shown.entries.map(\.id) == ["e2", "e3", "e4", "e5"])
        let next = try #require(shown.entries.first)
        #expect(next.isNext)
    }

    @Test func showsTheLastEventsWhenTheDayIsOver() {
        let events = (0 ..< 4).map { event("e\($0)", date(2, 8 + $0), date(2, 8 + $0, 30)) }
        let shown = sections(events, now: date(2, 20)).today.windowed(rows: 2)
        #expect(shown.entries.map(\.id) == ["e2", "e3"])
    }

    @Test func dropsFollowingDaysThatHaveNoRoom() {
        let events = (0 ..< 6).map { event(
            "e\($0)",
            date(2, 17 + $0 / 2, $0 % 2 * 30),
            date(2, 17 + $0 / 2, 20 + $0 % 2 * 30)
        ) }
            + [event("tomorrow", date(3, 9), date(3, 10))]
        let result = sections(events, now: date(2, 16))
        let days = result.fitted(height: 140, rowHeight: 46, headingHeight: 34)
        #expect(days.count == 2)
        #expect(days[0].entries.count == 1)
        #expect(days[1].entries.count == 1)
        #expect(result.fitted(height: 46, rowHeight: 46, headingHeight: 34).count == 1)
    }

    @Test func onlyRowsWithACallThatIsNotOverOpenALink() throws {
        let url = try #require(URL(string: "https://meet.example.com/abc"))
        func call(_ id: String, _ start: Date, _ end: Date) -> AgendaEvent {
            AgendaEvent(id: id, title: id, start: start, end: end, callURL: url)
        }
        let result = sections([
            call("over", date(2, 9), date(2, 10)),
            call("now", date(2, 16), date(2, 17)),
            event("plain", date(2, 18), date(2, 19)),
            call("tomorrow", date(3, 9), date(3, 10)),
        ])
        #expect(result.today.entries.map(\.joinURL) == [nil, url, nil])
        #expect(result.tomorrow.entries.map(\.joinURL) == [url])
    }

    @Test func roundsDurationsUp() {
        #expect(AgendaDuration(7740) == AgendaDuration(hours: 2, minutes: 9))
        #expect(AgendaDuration(0).minutes == 1)
        #expect(AgendaDuration(59.2).minutes == 1)
        #expect(AgendaDuration(3600).hours == 1)
        #expect(AgendaDuration(3601).minutes == 1)
    }
}

extension AgendaDuration {
    init(hours: Int, minutes: Int) {
        self.init(TimeInterval(hours * 3600 + minutes * 60))
    }
}
