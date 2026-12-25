import AppKit
import Foundation
@testable import GlassWorkCore
@testable import GlassWorkUI
import SnapshotTesting
import SwiftUI
import Testing

/// Calendar, Ends In and To-Dos panels on made-up events and reminders, at 9:41 on Monday 2 November 2026.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct YourDayPanelSnapshotTests {
    /// A moment on the design's day, in this Mac's time zone, so times read the same everywhere.
    static func at(_ hour: Int, _ minute: Int, day: Int = 2) -> Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute))!
    }

    private let now = at(9, 41)
    private let call = URL(string: "https://meet.example.com/abc")

    private var calendarEvents: [AgendaEvent] {
        [
            AgendaEvent(id: "1", title: "Standup", start: Self.at(9, 30), end: Self.at(9, 45), callURL: call),
            AgendaEvent(
                id: "2", title: "Design review", start: Self.at(10, 30), end: Self.at(11, 30), location: "Zoom",
                callURL: call
            ),
            AgendaEvent(
                id: "3", title: "Yoga", start: Self.at(11, 50), end: Self.at(12, 50), calendarColor: "#EC4899",
                location: "Studio Flow"
            ),
            AgendaEvent(
                id: "4", title: "1:1 with Sam", start: Self.at(15, 0), end: Self.at(15, 30), calendarColor: "#A855F7"
            ),
            AgendaEvent(
                id: "5", title: "Pick up parcel", start: Self.at(18, 0), end: Self.at(18, 0),
                calendarColor: "#5BD45F", location: "Pickup point"
            ),
            AgendaEvent(
                id: "6", title: "Team planning", start: Self.at(10, 0, day: 3), end: Self.at(11, 0, day: 3),
                location: "Room 4"
            ),
        ]
    }

    @Test(arguments: [true, false])
    func calendar(dark: Bool) {
        let view = CalendarPanelContent(
            access: .granted, isLoaded: true, events: calendarEvents, now: now, request: {}
        )
        snapshotPanel(view, name: "calendar-panel", dark: dark)
    }

    @Test(arguments: [true, false])
    func calendarWithNothingLeftToday(dark: Bool) {
        let view = CalendarPanelContent(
            access: .granted, isLoaded: true, events: [calendarEvents[5]], now: now, request: {}
        )
        snapshotPanel(view, name: "calendar-panel-empty", dark: dark)
    }

    private var endsInEvents: [AgendaEvent] {
        [
            AgendaEvent(id: "1", title: "Standup", start: Self.at(9, 30), end: Self.at(9, 45), callURL: call),
            AgendaEvent(
                id: "2", title: "Focus block", start: Self.at(9, 0), end: Self.at(10, 4), calendarColor: "#A855F7"
            ),
            AgendaEvent(
                id: "3", title: "Office hours", start: Self.at(8, 0), end: Self.at(12, 0), calendarColor: "#5BD45F"
            ),
            AgendaEvent(id: "4", title: "Design review", start: Self.at(10, 30), end: Self.at(11, 30)),
        ]
    }

    @Test(arguments: [true, false])
    func endsIn(dark: Bool) {
        let view = EndsInPanelContent(access: .granted, events: endsInEvents, now: now, request: {})
        snapshotPanel(view, name: "ends-in-panel", dark: dark)
    }

    @Test(arguments: [true, false])
    func endsInWhenFree(dark: Bool) {
        let view = EndsInPanelContent(access: .granted, events: [endsInEvents[3]], now: now, request: {})
        snapshotPanel(view, name: "ends-in-panel-free", dark: dark)
    }

    private var todos: [TodoItem] {
        [
            TodoItem(
                id: "1", title: "Send invoice to Pocket", listName: "Work", due: Self.at(18, 0), isFlagged: true,
                priority: 5
            ),
            TodoItem(id: "2", title: "Review PR #128", listName: "Work", due: Self.at(0, 0, day: 1)),
            TodoItem(id: "3", title: "Book flights to Tbilisi", listName: "Work", due: Self.at(0, 0, day: 6)),
            TodoItem(
                id: "4", title: "Renew glasswork.app domain", listName: "Work", due: Self.at(0, 0, day: 12),
                isFlagged: true, priority: 0
            ),
            TodoItem(id: "5", title: "Call the bank", listName: "Work"),
        ]
    }

    private let lists = [
        CalendarChoice(id: "work", title: "Work", account: "iCloud", color: "#3B82F6"),
        CalendarChoice(id: "home", title: "Home", account: "iCloud", color: "#F59E0B"),
    ]

    /// A store in a folder of its own, so nothing reaches the real snapshots.
    private func everyday(_ change: (inout EverydayData) -> Void) -> SystemMonitor {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let store = EverydayStore(store: SnapshotStore(directory: folder))
        store.update(change)
        return SystemMonitor(everyday: store)
    }

    @Test(arguments: [true, false])
    func worldClocks(dark: Bool) {
        let monitor = everyday { data in
            data.cities = [
                WorldCity(name: "Here", timeZone: TimeZone.current.identifier),
                WorldCity(name: "London", timeZone: "Europe/London"),
                WorldCity(name: "New York", timeZone: "America/New_York"),
                WorldCity(name: "San Francisco", timeZone: "America/Los_Angeles"),
                WorldCity(name: "Tokyo", timeZone: "Asia/Tokyo"),
                WorldCity(name: "Sydney", timeZone: "Australia/Sydney"),
            ]
        }
        snapshotPanel(WorldClocksPanel(monitor: monitor, fixedNow: now), name: "world-clocks-panel", dark: dark)
    }

    @Test(arguments: [true, false])
    func timers(dark: Bool) {
        let monitor = everyday { data in
            var focus = CountdownTimer(title: "Focus", duration: 25 * 60, start: Self.at(9, 30))
            focus.togglePause(at: Self.at(9, 36, day: 2).addingTimeInterval(55))
            data.timers = [
                CountdownTimer(title: "Tea", duration: 5 * 60, start: now.addingTimeInterval(-48)),
                CountdownTimer(title: "Laundry", duration: 60 * 60, start: now.addingTimeInterval(-21 * 60 - 40)),
                focus,
            ]
        }
        snapshotPanel(TimersPanel(monitor: monitor, fixedNow: now), name: "timers-panel", dark: dark)
    }

    @Test(arguments: [true, false])
    func countdown(dark: Bool) {
        let monitor = everyday { data in
            data.dates = [
                ImportantDate(title: "Lisbon trip", date: Self.at(0, 0, day: 14), added: Self.at(0, 0, day: -17)),
                ImportantDate(title: "Sam’s birthday", date: Self.at(0, 0, day: 20), repeats: .yearly),
                ImportantDate(title: "Product launch", date: Self.at(0, 0, day: 31), added: Self.at(0, 0, day: -10)),
                ImportantDate(title: "New Year", date: Self.at(0, 0, day: 62), repeats: .yearly),
                ImportantDate(title: "Passport renewal", date: Self.at(0, 0, day: 135), added: Self.at(0, 0, day: -12)),
            ]
        }
        snapshotPanel(CountdownPanel(monitor: monitor, fixedNow: now), name: "countdown-panel", dark: dark)
    }

    @Test(arguments: [true, false])
    func sunAndMoonInTheMorning(dark: Bool) {
        let store = WeatherStore(fetcher: NoNetwork(), store: SnapshotStore(directory: sampleFolder()))
        var settings = WeatherSettings()
        settings.places = [WeatherPlace(id: 1, name: "Moscow", country: "Russia", latitude: 55.75, longitude: 37.62)]
        store.apply(settings)
        let monitor = SystemMonitor(weather: store)
        let morning = Date(timeIntervalSince1970: 1_793_601_660) // 2 Nov 2026, 9:41 in Moscow
        snapshotPanel(SunMoonPanel(monitor: monitor, moment: morning), name: "sun-moon-panel", dark: dark)
    }

    @Test(arguments: [true, false])
    func notes(dark: Bool) {
        let monitor = everyday { data in
            data.note = [
                "Call the bank about the card", "Buy: oat milk, lemons, coffee beans", "Ask Sam about the launch date",
            ].joined(separator: "\n")
        }
        snapshotPanel(NotesPanel(monitor: monitor), name: "notes-panel", dark: dark)
    }

    @Test(arguments: [true, false])
    func colours(dark: Bool) {
        let monitor = everyday { data in
            data.colors = ["#6B5BB5", "#F59E0B", "#14B8A6"]
        }
        snapshotPanel(ColoursPanel(monitor: monitor), name: "colours-panel", dark: dark)
    }

    @Test(arguments: [true, false])
    func todos(dark: Bool) {
        let view = TodosPanelContent(
            access: .granted, todos: todos, lists: lists, destination: "work", now: now,
            toggle: { _, _ in }, add: { _, _ in }, request: {}
        )
        snapshotPanel(view, name: "todos-panel", dark: dark)
    }

    @Test(arguments: [true, false])
    func todosWriteError(dark: Bool) {
        let view = TodosPanelContent(
            access: .granted, todos: todos, lists: lists, destination: "work", hasWriteError: true, now: now,
            toggle: { _, _ in }, add: { _, _ in }, request: {}
        )
        snapshotPanel(view, name: "todos-panel-error", dark: dark)
    }
}

/// The words and numbers of the Your Day and Everyday panels.
@MainActor
struct YourDayPanelTextTests {
    @Test func aTimerTakesAnOptionalNameAfterTheTime() throws {
        let named = try #require(TimersPanel.parseEntry("7:30 Pasta"))
        #expect(named.seconds == 450)
        #expect(named.name == "Pasta")
        let spaced = try #require(TimersPanel.parseEntry("1h 15m tea break"))
        #expect(spaced.seconds == 4500)
        #expect(spaced.name == "tea break")
        #expect(TimersPanel.parseEntry("90s")?.name == nil)
        #expect(TimersPanel.parseEntry("90с")?.seconds == 90)
        #expect(TimersPanel.parseEntry("1ч 15м чай")?.seconds == 4500)
        #expect(TimersPanel.parseEntry("Pasta") == nil)
    }

    @Test func presetsOfWholeHoursReadAsHours() {
        #expect(TimersPanel.presetTitle(60) == "1 hr")
        #expect(TimersPanel.presetTitle(45) == "45 min")
    }

    @Test func countdownSaysOneDayInTheSingular() {
        #expect(CountdownPanel.daysText(1) == "1 day")
        #expect(CountdownPanel.daysText(12) == "12 days")
        #expect(CountdownPanel.daysText(0) == "Today")
    }

    @Test func aOneOffDateFillsItsRingFromWhenItWasAdded() {
        let added = Date(timeIntervalSince1970: 0)
        let date = ImportantDate(title: "Trip", date: added.addingTimeInterval(10 * 86400), added: added)
        #expect(abs(date.elapsedShare(at: added.addingTimeInterval(5 * 86400)) - 0.5) < 0.001)
        #expect(ImportantDate(title: "Old", date: date.date).elapsedShare(at: added) == 0)
    }
}
