import Foundation
@testable import GlassWorkCore
import Testing

struct ReviewRegressionTests {
    @Test func movingASelectionKeepsHiddenAndMissingSources() {
        let selected = DeveloperOptions.decode("A\nmissing\nC")
        let reordered = DeveloperSourceOrder.movingUp("C", selected: selected, available: ["A", "B", "C"])
        #expect(reordered == ["C", "missing", "A"])
        #expect(!reordered.contains("B"))
        #expect(DeveloperSourceOrder.movingUp("B", selected: selected, available: ["A", "B", "C"]) == selected)
        #expect(DeveloperSourceOrder.movingUp("C", selected: [], available: ["A", "B", "C"]) == ["A", "C", "B"])
    }

    @Test func islandRatesUseEachPairsPrecision() {
        let now = Date()
        let first = RatePair(base: "USD", quote: "RUB")
        let second = RatePair(base: "EUR", quote: "USD")
        var input = IslandInput()
        input.ratesSettings.decimalPlaces = 2
        input.ratesSettings.pairDecimals[first.id] = 4
        input.rates = [first, second].map {
            RateQuote(pair: $0, source: .cbr, value: 1.23456, change: 0, history: [], date: now)
        }
        let reading = IslandMiniReading.readings(from: input, now: now)[.rates]
        #expect(reading?.value == "USD \(Format.exchangeRate(1.23456, digits: 4))")
        #expect(reading?.detail == "EUR \(Format.exchangeRate(1.23456, digits: 2))")
    }

    @Test(arguments: [-10, 31])
    func monthMarkersIgnoreUpcomingHoursButKeepOtherFilters(offset: Int) throws {
        let calendar = Calendar.current
        let now = calendar.startOfDay(for: Date())
        let start = try #require(calendar.date(byAdding: .day, value: offset, to: now))
        let event = AgendaEvent(
            id: "event",
            title: "Meeting",
            start: start,
            end: start.addingTimeInterval(3600),
            calendarID: "work"
        )
        var options = CalendarOptions()
        options.windowHours = 1
        #expect(options.apply(to: [event], at: now).isEmpty)
        #expect(WidgetInstanceSelection.eventDays(options.monthEvents([event], at: now), in: start)
            == [calendar.component(.day, from: start)])
        var declined = event
        declined.isDeclined = true
        #expect(options.monthEvents([declined], at: now).isEmpty)
        var allDay = event
        allDay.isAllDay = true
        #expect(options.monthEvents([allDay], at: now).isEmpty)
    }

    @MainActor @Test func sharedSelectionSurvivesTheFullWidgetSnapshotPath() throws {
        let now = Date()
        let monitor = SystemMonitor()
        let work = CalendarChoice(id: "work", title: "Work", account: "", color: "#3070FF")
        let hidden = CalendarChoice(id: "hidden", title: "Hidden", account: "", color: "#FF7030")
        monitor.agenda.calendarOptions = CalendarOptions(options: [ItemOption.hiddenCalendars: "hidden"])
        monitor.agenda.calendars = [work, hidden]
        let events = [work, hidden].enumerated().map { index, choice in
            let start = Calendar.current.dateInterval(of: .month, for: now)!.start
                .addingTimeInterval(Double(index + 1) * 86400 + 3600)
            return AgendaEvent(
                id: choice.id,
                title: "Meeting",
                start: start,
                end: start.addingTimeInterval(3600),
                calendarID: choice.id
            )
        }
        monitor.agenda.widgetMonth = WidgetCalendarMonth(events: events, month: now)
        let snapshot = monitor.widgetSnapshot(for: [.calendarMonth], at: now)
        let decoded = try JSONDecoder().decode(WidgetSnapshot.self, from: JSONEncoder().encode(snapshot))
        let result = WidgetInstanceSelection().project(decoded, at: now, kind: .calendarMonth)
        #expect(result.calendarEventDays == WidgetInstanceSelection.eventDays([events[0]], in: now))
        #expect(result.calendarEventDays?.isEmpty == false)
        var olderSnapshot = decoded
        olderSnapshot.calendarEventDays = nil
        #expect(WidgetInstanceSelection().project(olderSnapshot, at: now, kind: .calendarMonth)
            .calendarEventDays == result.calendarEventDays)
    }
}

@MainActor
struct ReminderFailureTests {
    private final class Writer: ReminderWriting {
        var fails = true
        func add(title _: String, listID _: String?) throws {
            if fails { throw ReminderWriteError.unavailable }
        }

        func setCompleted(_: TodoItem, _: Bool) throws {
            if fails { throw ReminderWriteError.unavailable }
        }
    }

    @Test func failedSaveKeepsDraftAndSurfacesFailureThenRetryClearsIt() {
        let writer = Writer()
        let agenda = AgendaStore(reminderWriter: writer)
        var edit = TodoEditState()
        edit.draft = "Remember this"
        edit.submit { try agenda.addTodo(title: $0) }
        #expect(edit.draft == "Remember this")
        #expect(edit.hasError)
        #expect(agenda.reminderWriteFailed)
        writer.fails = false
        edit.submit { try agenda.addTodo(title: $0) }
        #expect(edit.draft.isEmpty)
        #expect(!edit.hasError)
        #expect(!agenda.reminderWriteFailed)
    }

    @Test func failedCompletionReportsFailure() {
        let agenda = AgendaStore(reminderWriter: Writer())
        let item = TodoItem(id: "item", title: "Task", listName: "Work", listColor: "#3070FF")
        var edit = TodoEditState()
        #expect(!edit.perform { try agenda.setCompleted(item, true) })
        #expect(edit.hasError)
        #expect(agenda.reminderWriteFailed)
    }
}
