import EventKit
import Foundation
import Observation

public enum DataAccess: String, Codable, Sendable, Equatable {
    case notAsked, granted, denied

    init(_ status: EKAuthorizationStatus) {
        switch status {
        case .fullAccess, .authorized: self = .granted
        case .notDetermined: self = .notAsked
        default: self = .denied
        }
    }
}

/// Calendar events and reminders. Access is requested only from an explicit button in a panel.
@MainActor
@Observable
public final class AgendaStore {
    public private(set) var eventsAccess: DataAccess
    public private(set) var remindersAccess: DataAccess
    public private(set) var reminderWriteFailed = false
    /// Today and tomorrow.
    private var loadedEvents: [AgendaEvent] = []
    public var events: [AgendaEvent] { calendarOptions.apply(to: loadedEvents, at: Date()) }
    /// The next two weeks, for the Up Next widget. `events` is the part of it that starts today or tomorrow.
    private var loadedOutlook: [AgendaEvent] = []
    public var outlook: [AgendaEvent] { calendarOptions.apply(to: loadedOutlook, at: Date()) }
    /// False until the first read of events has finished, so a panel can tell "loading" from "no events".
    public private(set) var eventsLoaded = false
    private var loadedTodos: [TodoItem] = []
    public var todos: [TodoItem] { todoOptions.arranged(loadedTodos, now: Date()) }
    public var widgetTodos: [TodoItem] { loadedTodos }
    public private(set) var loadedWidgetListIDs: Set<String> = []
    @ObservationIgnored private var widgetListIDs: Set<String> = []
    @ObservationIgnored private var reminderLoad = 0

    public func configureTaskWidgets(listIDs: Set<String>) {
        guard listIDs != widgetListIDs else { return }
        widgetListIDs = listIDs
        if remindersAccess == .granted { loadReminders() }
    }

    /// Every calendar on the Mac, shown or not.
    public internal(set) var calendars: [CalendarChoice] = []
    /// Every Reminders list on the Mac, shown or not.
    public private(set) var reminderLists: [CalendarChoice] = []
    /// The list the Reminders app puts a new item in.
    public private(set) var defaultListID: String?

    public var todoOptions = TodoOptions() {
        didSet {
            if todoOptions != oldValue, remindersAccess == .granted {
                loadReminders()
            }
        }
    }

    public var calendarOptions = CalendarOptions() {
        didSet {
            if calendarOptions != oldValue, eventsAccess == .granted {
                loadEvents()
            }
        }
    }

    public private(set) var widgetEvents: [AgendaEvent] = []
    public internal(set) var widgetMonth: WidgetCalendarMonth?
    public private(set) var loadedWidgetCalendarIDs: Set<String> = []
    @ObservationIgnored private var widgetCalendarIDs: Set<String> = []
    @ObservationIgnored private var hasMonthWidget = false

    /// Only explicitly selected calendars and the global set are read, while a calendar widget is placed.
    public func configureWidgets(calendarIDs: Set<String>, includesMonth: Bool) {
        guard calendarIDs != widgetCalendarIDs || includesMonth != hasMonthWidget else { return }
        widgetCalendarIDs = calendarIDs
        hasMonthWidget = includesMonth
        if eventsAccess == .granted { loadEvents() }
    }

    @ObservationIgnored private let store = EKEventStore()
    @ObservationIgnored private let reminderWriter: (any ReminderWriting)?

    public init(reminderWriter: (any ReminderWriting)? = nil) {
        self.reminderWriter = reminderWriter
        eventsAccess = DataAccess(EKEventStore.authorizationStatus(for: .event))
        remindersAccess = DataAccess(EKEventStore.authorizationStatus(for: .reminder))
        NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged,
            object: store,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        refresh()
    }

    public func requestEventsAccess() async {
        _ = try? await store.requestFullAccessToEvents()
        eventsAccess = DataAccess(EKEventStore.authorizationStatus(for: .event))
        refresh()
    }

    public func requestRemindersAccess() async {
        _ = try? await store.requestFullAccessToReminders()
        remindersAccess = DataAccess(EKEventStore.authorizationStatus(for: .reminder))
        refresh()
    }

    public func refresh() {
        if eventsAccess == .granted {
            if eventsLoaded {
                loadEvents()
            } else {
                // The first read can take a moment, so the panel gets to show its loading state first.
                Task { @MainActor [weak self] in self?.loadEvents() }
            }
        }
        if remindersAccess == .granted {
            loadReminders()
        }
    }

    public func setCompleted(_ item: TodoItem, _ completed: Bool) throws {
        try writeReminder {
            try (reminderWriter ?? EventKitReminderWriter(store: store)).setCompleted(item, completed)
        }
    }

    /// Adds to the given list when it still exists and takes new items, and to the default list otherwise.
    public func addTodo(title: String, listID: String? = nil) throws {
        try writeReminder {
            try (reminderWriter ?? EventKitReminderWriter(store: store)).add(title: title, listID: listID)
        }
    }

    /// A closed panel does not keep an old failure for its next opening.
    public func dismissReminderError() {
        reminderWriteFailed = false
    }

    private func writeReminder(_ write: () throws -> Void) throws {
        do {
            try write()
            reminderWriteFailed = false
            refresh()
        } catch {
            reminderWriteFailed = true
            throw error
        }
    }

    /// The colours of the calendars with events on each day of the month, up to three a day, in order of the
    /// events. Empty without access.
    public func eventColours(in month: Date) -> [Int: [String]] {
        guard eventsAccess == .granted,
              let interval = Calendar.current.dateInterval(of: .month, for: month)
        else { return [:] }
        let shown = store.calendars(for: .event).filter { calendarOptions.shows(Self.calendarChoice($0)) }
        guard !shown.isEmpty else { return [:] }
        let predicate = store.predicateForEvents(withStart: interval.start, end: interval.end, calendars: shown)
        let calendar = Calendar.current
        var colours: [Int: [String]] = [:]
        let events = store.events(matching: predicate)
            .filter { !calendarOptions.monthEvents([Self.agendaEvent($0)], at: Date()).isEmpty }
            .sorted { ($0.startDate ?? .distantPast) < ($1.startDate ?? .distantPast) }
        for event in events {
            guard let start = event.startDate, let end = event.endDate else { continue }
            let colour = Self.hex(event.calendar?.cgColor)
            let last = min(max(end.addingTimeInterval(-1), start), interval.end.addingTimeInterval(-1))
            var day = calendar.startOfDay(for: max(start, interval.start))
            while day <= last {
                let number = calendar.component(.day, from: day)
                var list = colours[number] ?? []
                if list.count < 3, !list.contains(colour) {
                    list.append(colour)
                }
                colours[number] = list
                guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
                day = next
            }
        }
        return colours
    }

    /// Days of the month (1...31) that have at least one event in a shown calendar. Empty without access.
    public func eventDays(in month: Date) -> Set<Int> {
        guard eventsAccess == .granted,
              let interval = Calendar.current.dateInterval(of: .month, for: month)
        else { return [] }
        let shown = store.calendars(for: .event).filter { calendarOptions.shows(Self.calendarChoice($0)) }
        guard !shown.isEmpty else { return [] }
        let predicate = store.predicateForEvents(withStart: interval.start, end: interval.end, calendars: shown)
        let calendar = Calendar.current
        var days = Set<Int>()
        for event in store.events(matching: predicate) where
            !calendarOptions.monthEvents([Self.agendaEvent(event)], at: Date()).isEmpty
        {
            guard let start = event.startDate, let end = event.endDate else { continue }
            // Events end at the start of the next day when they fill the day, so the last moment counts.
            // Only the days inside the month are walked, however long the event runs.
            let last = min(max(end.addingTimeInterval(-1), start), interval.end.addingTimeInterval(-1))
            var day = calendar.startOfDay(for: max(start, interval.start))
            while day <= last {
                days.insert(calendar.component(.day, from: day))
                guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
                day = next
            }
        }
        return days
    }

    private func loadEvents() {
        let start = Calendar.current.startOfDay(for: Date())
        let end = Calendar.current.date(byAdding: .day, value: 14, to: start) ?? start.addingTimeInterval(86400 * 14)
        let shortEnd = Calendar.current.date(byAdding: .day, value: 2, to: start) ?? end
        let all = store.calendars(for: .event)
        calendars = all.map(Self.calendarChoice).sorted { ($0.account, $0.title) < ($1.account, $1.title) }
        let shown = all.filter { calendarOptions.shows(Self.calendarChoice($0)) }
        loadWidgetEvents(all: all, global: shown, start: start, end: end)
        // An empty list would mean every calendar to EventKit, as nil does not.
        guard !shown.isEmpty else {
            loadedEvents = []
            loadedOutlook = []
            eventsLoaded = true
            return
        }
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: shown)
        loadedOutlook = store.events(matching: predicate).map(Self.agendaEvent).sorted { $0.start < $1.start }
        loadedEvents = loadedOutlook.filter { $0.start < shortEnd }
        eventsLoaded = true
    }

    private func loadWidgetEvents(all: [EKCalendar], global: [EKCalendar], start: Date, end: Date) {
        let ids = widgetCalendarIDs.union(hasMonthWidget ? Set(global.map(\.calendarIdentifier)) : [])
        let selected = all.filter { ids.contains($0.calendarIdentifier) }
        loadedWidgetCalendarIDs = Set(selected.map(\.calendarIdentifier))
        widgetMonth = nil
        guard !selected.isEmpty else {
            widgetEvents = []
            return
        }
        let month = Calendar.current.dateInterval(of: .month, for: start)
        let predicate = store.predicateForEvents(
            withStart: hasMonthWidget ? month?.start ?? start : start,
            end: hasMonthWidget ? max(month?.end ?? end, end) : end,
            calendars: selected
        )
        let events = store.events(matching: predicate).map(Self.agendaEvent)
        widgetEvents = WidgetInstanceData.boundedEvents(events.filter { $0.end > start && $0.start < end })
        if hasMonthWidget {
            let options = calendarOptions.selecting(loadedWidgetCalendarIDs, among: calendars)
            widgetMonth = WidgetCalendarMonth(
                events: options.apply(to: events, at: start, limitsTime: false), month: start
            )
        }
    }

    private static func calendarChoice(_ calendar: EKCalendar) -> CalendarChoice {
        CalendarChoice(
            id: calendar.calendarIdentifier,
            title: calendar.title,
            account: calendar.source?.title ?? "",
            color: hex(calendar.cgColor),
            isBirthdays: calendar.type == .birthday,
            isHolidays: calendar.isSubscribed && isHoliday(calendar.title)
        )
    }

    /// EventKit exposes birthdays directly; holiday feeds are subscribed calendars with a localized title.
    private static func isHoliday(_ title: String) -> Bool {
        let title = title.lowercased()
        return ["holiday", "праздник", "празднич"].contains { title.contains($0) }
    }

    private static func agendaEvent(_ event: EKEvent) -> AgendaEvent {
        let declined = event.attendees?.contains { $0.isCurrentUser && $0.participantStatus == .declined } ?? false
        return AgendaEvent(
            id: event.eventIdentifier ?? UUID().uuidString,
            title: event.title ?? "",
            start: event.startDate,
            end: event.endDate,
            isAllDay: event.isAllDay,
            isDeclined: declined,
            calendarColor: hex(event.calendar?.cgColor),
            location: event.location,
            callURL: event.url.flatMap { CallLink.find(in: [$0.absoluteString]) }
                ?? CallLink.find(in: [event.location, event.notes]),
            calendarID: event.calendar?.calendarIdentifier,
            isTentative: event.status == .tentative || (event.attendees?.contains {
                $0.isCurrentUser && $0.participantStatus == .tentative
            } ?? false),
            isSpecialCalendar: event.calendar.map { $0.type == .birthday || ($0.isSubscribed && isHoliday($0.title)) }
        )
    }

    private func loadReminders() {
        let all = store.calendars(for: .reminder)
        reminderLists = all.map(Self.listChoice).sorted { ($0.account, $0.title) < ($1.account, $1.title) }
        defaultListID = store.defaultCalendarForNewReminders()?.calendarIdentifier
        reminderLoad += 1
        let generation = reminderLoad
        loadedWidgetListIDs = []
        let shown = all
            .filter { todoOptions.shows(Self.listChoice($0)) || widgetListIDs.contains($0.calendarIdentifier) }
        let listIDs = Set(shown.map(\.calendarIdentifier))
        // An empty list would mean every list to EventKit, as nil does not.
        guard !shown.isEmpty else {
            loadedTodos = []
            return
        }
        let predicate = store.predicateForIncompleteReminders(
            withDueDateStarting: nil,
            ending: nil,
            calendars: shown
        )
        store.fetchReminders(matching: predicate) { [weak self] reminders in
            let items = (reminders ?? []).map(Self.todoItem)
            Task { @MainActor in
                guard let self, self.reminderLoad == generation else { return }
                self.addCompleted(to: items, listIDs: listIDs, generation: generation)
            }
        }
    }

    private static func listChoice(_ list: EKCalendar) -> CalendarChoice {
        CalendarChoice(
            id: list.calendarIdentifier,
            title: list.title,
            account: list.source?.title ?? "",
            color: hex(list.cgColor),
            isEditable: list.allowsContentModifications
        )
    }

    /// The same access covers ticked reminders, so this asks for nothing new.
    private func addCompleted(to open: [TodoItem], listIDs: Set<String>, generation: Int) {
        guard let seconds = todoOptions.completed.seconds else {
            loadedTodos = open
            loadedWidgetListIDs = listIDs
            return
        }
        let predicate = store.predicateForCompletedReminders(
            withCompletionDateStarting: Date().addingTimeInterval(-seconds),
            ending: nil,
            calendars: store.calendars(for: .reminder).filter { listIDs.contains($0.calendarIdentifier) }
        )
        store.fetchReminders(matching: predicate) { [weak self] reminders in
            let done = (reminders ?? []).map(Self.todoItem)
            Task { @MainActor in
                guard let self, self.reminderLoad == generation else { return }
                self.loadedTodos = open + done
                self.loadedWidgetListIDs = listIDs
            }
        }
    }

    private nonisolated static func todoItem(_ reminder: EKReminder) -> TodoItem {
        TodoItem(
            id: reminder.calendarItemIdentifier,
            title: reminder.title ?? "",
            listName: reminder.calendar?.title ?? "",
            listColor: hex(reminder.calendar?.cgColor),
            due: reminder.dueDateComponents?.date,
            isFlagged: TodoPriority(reminders: reminder.priority) == .high,
            isCompleted: reminder.isCompleted,
            completedAt: reminder.completionDate,
            priority: reminder.priority > 0 ? reminder.priority : nil,
            listID: reminder.calendar?.calendarIdentifier
        )
    }

    private nonisolated static func hex(_ color: CGColor?) -> String {
        guard let parts = color?.converted(
            to: CGColorSpace(name: CGColorSpace.sRGB)!,
            intent: .defaultIntent,
            options: nil
        )?.components, parts.count >= 3 else { return "#3B82F6" }
        let values = parts.prefix(3).map { Int(($0 * 255).rounded()) }
        return String(format: "#%02X%02X%02X", values[0], values[1], values[2])
    }
}
