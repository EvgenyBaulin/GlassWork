import Foundation
@testable import GlassWorkCore
import Testing

struct TaskWeatherClockTests {
    private var now: Date { instant("2026-03-08T16:30:45Z") }
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York") ?? .gmt
        return calendar
    }

    private func instant(_ text: String) -> Date {
        ISO8601DateFormatter().date(from: text) ?? .distantPast
    }

    private var lists: [CalendarChoice] {
        [
            CalendarChoice(id: "personal", title: "Tasks", account: "iCloud", color: "#3070FF"),
            CalendarChoice(id: "work", title: "Tasks", account: "Exchange", color: "#FF7030"),
        ]
    }

    private var tasks: [TodoItem] {
        [
            TodoItem(
                id: "late",
                title: "Overdue",
                listName: "Tasks",
                due: instant("2026-03-07T17:00:00Z"),
                priority: 1,
                listID: "work"
            ),
            TodoItem(
                id: "today",
                title: "Today",
                listName: "Tasks",
                due: instant("2026-03-08T20:00:00Z"),
                priority: 5,
                listID: "personal"
            ),
            TodoItem(
                id: "tomorrow",
                title: "Tomorrow",
                listName: "Tasks",
                due: instant("2026-03-09T14:00:00Z"),
                priority: 9,
                listID: "personal"
            ),
            TodoItem(id: "undated", title: "No date", listName: "Tasks", listID: "work"),
            TodoItem(
                id: "future",
                title: "Next month",
                listName: "Tasks",
                due: instant("2026-04-15T17:00:00Z"),
                listID: "personal"
            ),
        ]
    }

    @Test func decodingDefaultsAndOldSettings() throws {
        let empty = Data("{}".utf8)
        #expect(try JSONDecoder().decode(TodoOptions.self, from: empty) == TodoOptions())
        #expect(try JSONDecoder().decode(WeatherOptions.self, from: empty) == WeatherOptions())
        #expect(try JSONDecoder().decode(WorldClockOptions.self, from: empty) == WorldClockOptions())
        let old = try JSONDecoder().decode(
            AppSettings.self,
            from: Data("{\"weather\":{\"useCurrentLocation\":true}}".utf8)
        )
        #expect(old.weather.options == WeatherOptions())
        #expect(old.weather.useCurrentLocation)
        #expect(TodoOptions(options: old.module(.todos)?.options ?? [:]) == TodoOptions())
        #expect(WorldClockOptions(options: old.module(.worldClocks)?.options ?? [:]).format == .system)
        let item = try JSONDecoder().decode(TodoItem.self, from: Data(
            """
            {"id":"old","title":"Old","listName":"Tasks","listColor":"#3070FF",
             "isFlagged":false,"isCompleted":false}
            """.utf8
        ))
        #expect(item.listID == nil)
        #expect(TodoOptions().arranged([item], now: now) == [item])
    }

    @Test func unknownOptionValuesKeepUsableDefaults() throws {
        let options = TodoOptions(options: ["todoHorizon": "later", "todoMinimumPriority": "99", "todoRowLimit": "-10"])
        #expect(options.horizon == .any)
        #expect(options.minimumPriority == .none)
        #expect(options.rowLimit == 0)
        let weather = try JSONDecoder().decode(WeatherOptions.self, from: Data(
            """
            {"temperature":"unknown","wind":"unknown","hours":999,"days":-99}
            """.utf8
        ))
        #expect(weather.temperature == nil)
        #expect(weather.wind == .system)
        #expect(weather.hours == 12)
        #expect(weather.days == -1)
        #expect(WorldClockOptions(options: ["clockFormat": "unknown"]).format == .system)
    }

    @Test func sameNamedListsKeepSeparateIdentityAndGroups() {
        let groups = TodoGroup.groups(of: tasks)
        #expect(groups.map(\.id) == ["work", "personal"])
        #expect(groups.map(\.name) == ["Tasks", "Tasks"])
        let options = TodoOptions().selecting(["work"], among: lists)
        #expect(options.arranged(tasks, now: now).map(\.id) == ["late", "undated"])
        #expect(TodoOptions().selecting([], among: lists).arranged(tasks, now: now).isEmpty)
    }

    @Test func dueHorizonsIncludeOverdueAndTreatUndatedIndependently() {
        var options = TodoOptions()
        options.horizon = .today
        #expect(options.arranged(tasks, now: now, calendar: calendar).map(\.id) == ["late", "today", "undated"])
        options.includesUndated = false
        #expect(options.arranged(tasks, now: now, calendar: calendar).map(\.id) == ["late", "today"])
        options.horizon = .week
        #expect(options.arranged(tasks, now: now, calendar: calendar).map(\.id) == ["late", "today", "tomorrow"])
        options.horizon = .month
        #expect(options.arranged(tasks, now: now, calendar: calendar).map(\.id) == ["late", "today", "tomorrow"])
        #expect(TodoHorizon.today.end(at: now, calendar: calendar) == instant("2026-03-09T04:00:00Z"))
        let beforeDST = instant("2026-03-08T05:30:00Z")
        #expect(TodoHorizon.today.end(at: beforeDST, calendar: calendar)?
            .timeIntervalSince(calendar.startOfDay(for: beforeDST)) == 82800.0)
    }

    @Test(arguments: TodoPriority.allCases)
    func minimumPriorityFiltersEveryLevel(priority: TodoPriority) {
        var options = TodoOptions()
        options.minimumPriority = priority
        #expect(options.arranged(tasks, now: now).allSatisfy { $0.level >= priority })
        #expect(options.arranged(tasks, now: now).count == tasks.count { $0.level >= priority })
    }

    @Test(arguments: TodoFilter.allCases)
    func defaultFilterIsSharedWithProjection(filter: TodoFilter) {
        var options = TodoOptions()
        options.defaultFilter = filter
        #expect(options.filtered(tasks, at: now, calendar: calendar) == filter.apply(
            to: tasks,
            now: now,
            calendar: calendar
        ))
        options.rowLimit = 1
        #expect(options.limited(tasks).count == 1)
        #expect(options.filtered(tasks, at: now).count == filter.apply(to: tasks, now: now).count)
    }

    @Test func sortingAndCompletionRetentionSurviveRoundTrip() throws {
        var options = TodoOptions()
        options.sort = .dueDate
        options.completed = .day
        options.showsDue = false
        options.showsList = false
        options.showsPriority = false
        let decoded = try JSONDecoder().decode(TodoOptions.self, from: JSONEncoder().encode(options))
        #expect(decoded == options)
        let done = TodoItem(
            id: "done",
            title: "Done",
            listName: "Tasks",
            isCompleted: true,
            completedAt: now.addingTimeInterval(-60),
            listID: "work"
        )
        #expect(decoded.arranged(tasks + [done], now: now).last?.id == "done")
        #expect(decoded.arranged(tasks + [done], now: now.addingTimeInterval(2 * 86400)).allSatisfy { !$0.isCompleted })
        #expect(decoded.arranged(tasks, now: now).map(\.id) == ["late", "today", "tomorrow", "future", "undated"])
    }

    @Test func taskInstancesCanWidenGlobalListsAndFilters() {
        var source = WidgetSnapshot(date: now)
        let global = TodoOptions(options: [ItemOption.hiddenTodoLists: "work", ItemOption.todoDefaultFilter: "today"])
        source.todoOptions = global
        source.todos = global.filtered(tasks, at: now)
        var data = WidgetInstanceData()
        data.reminderLists = lists
        data.loadedReminderListIDs = Set(lists.map(\.id))
        data.todoItems = tasks
        source.instanceData = data
        let first = TasksWidgetIntent()
        first.lists = [WidgetTodoListEntity(lists[0])]
        first.filter = .all
        let second = TasksWidgetIntent()
        second.lists = [WidgetTodoListEntity(lists[1])]
        second.filter = .overdue
        let personal = first.selection.project(source, at: now, kind: .todo)
        let work = second.selection.project(source, at: now, kind: .todo)
        #expect(personal.todos.map(\.id) == ["today", "tomorrow", "future"])
        #expect(work.todos.map(\.id) == ["late"])
        #expect(work.todoSummary?.open == 1)
        #expect(source.todos.map(\.id) == ["today"])
        var inheritedLists = WidgetInstanceSelection()
        inheritedLists.todoFilter = .all
        #expect(inheritedLists.project(source, at: now).todos.map(\.id) == personal.todos.map(\.id))
        var missing = WidgetInstanceSelection()
        missing.todoListIDs = ["work", "removed"]
        #expect(missing.project(source, at: now) == source)
        source.instanceData?.loadedReminderListIDs = []
        missing.todoListIDs = ["work"]
        #expect(missing.project(source, at: now) == source)
    }

    @Test func oldSnapshotsDoNotRequireNewFields() throws {
        var source = WidgetSnapshot(date: now)
        source.todos = tasks
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(source)) as? [String: Any])
        for key in ["todoOptions", "weatherOptions", "worldClockOptions", "instanceData"] {
            object.removeValue(forKey: key)
        }
        let decoded = try JSONDecoder().decode(
            WidgetSnapshot.self,
            from: JSONSerialization.data(withJSONObject: object)
        )
        #expect(decoded.todoOptions == nil)
        #expect(decoded.weatherOptions == nil)
        #expect(decoded.worldClockOptions == nil)
        #expect(decoded.todos == tasks)
    }

    @Test func weatherConversionsAreIndependentOfSensors() {
        var options = WeatherOptions()
        options.temperature = .fahrenheit
        #expect(options.temperatureValue(0, shared: .celsius) == 32)
        #expect(options.degrees(0, shared: .celsius) == "32°")
        options.temperature = .celsius
        #expect(options.temperatureValue(100, shared: .fahrenheit) == 100)
        options.temperature = nil
        #expect(options.temperatureValue(0, shared: .fahrenheit) == 32)
        #expect(WeatherPrecipitationUnit.inches.value(25.4) == 1)
        #expect(WeatherPrecipitationUnit.millimetres.value(25.4) == 25.4)
        #expect(abs((WeatherWindUnit.kilometresPerHour.unit?.converter.value(fromBaseUnitValue: 10) ?? 0) - 36) < 0.001)
        #expect(abs((WeatherWindUnit.milesPerHour.unit?.converter.value(fromBaseUnitValue: 10) ?? 0) - 22.3694) < 0.001)
        #expect(abs((WeatherWindUnit.knots.unit?.converter.value(fromBaseUnitValue: 10) ?? 0) - 19.4384) < 0.001)
        #expect(WeatherWindUnit.metresPerSecond.unit?.converter.value(fromBaseUnitValue: 10) == 10)
        #expect(options.hourCount(capacity: 7) == 7)
        options.hours = 3
        options.days = 0
        #expect(options.hourCount(capacity: 7) == 3)
        #expect(options.dayCount(capacity: 7) == 0)
    }

    @Test func clocksInheritRegionalFormatAndOverrideItIndependently() {
        var regional = RegionalSettings()
        regional.timeFormat = .twentyFourHour
        let base = Locale(identifier: "en_US")
        var options = WorldClockOptions()
        #expect(options.locale(regional: regional, base: base).hourCycle == .zeroToTwentyThree)
        options.format = .twelveHour
        #expect(options.locale(regional: regional, base: base).hourCycle == .oneToTwelve)
        options.labels["Asia/Tokyo"] = "Office"
        #expect(options.label(for: WorldCity(name: "Tokyo", timeZone: "Asia/Tokyo")) == "Office")
        options.labels["Asia/Tokyo"] = " "
        #expect(options.label(for: WorldCity(name: "Tokyo", timeZone: "Asia/Tokyo")) == "Tokyo")
        #expect(!WorldClockSeconds.hide.resolves(true))
        #expect(WorldClockSeconds.show.resolves(false))
        #expect(WorldClockSeconds.automatic.resolves(true))
    }

    @Test func clocksHandleDaylightSavingAndOvernightWorkingHours() throws {
        let zone = try #require(TimeZone(identifier: "America/New_York"))
        let city = WorldCity(name: "New York", timeZone: zone.identifier)
        #expect(city.offset(from: .gmt, at: instant("2026-03-08T06:59:00Z")) == -5 * 3600)
        #expect(city.offset(from: .gmt, at: instant("2026-03-08T07:01:00Z")) == -4 * 3600)
        var options = WorldClockOptions()
        options.workStart = 1
        options.workEnd = 3
        #expect(options.isWorking(at: instant("2026-03-08T06:59:00Z"), zone: zone))
        #expect(!options.isWorking(at: instant("2026-03-08T07:01:00Z"), zone: zone))
        options.workStart = 22
        options.workEnd = 6
        #expect(options.isWorking(at: instant("2026-03-09T03:00:00Z"), zone: zone))
        #expect(!options.isWorking(at: now, zone: zone))
        options.workEnd = 22
        #expect(!options.isWorking(at: now, zone: zone))
    }

    @Test func clockInstancesOverrideFormatAndLabelsWithoutChangingGlobalOptions() {
        var source = WidgetSnapshot(date: now)
        source.worldClockOptions = WorldClockOptions()
        source.everyday.cities = [WorldCity(name: "Tokyo", timeZone: "Asia/Tokyo")]
        var first = WidgetInstanceSelection()
        first.clockCityIDs = ["Asia/Tokyo"]
        first.clockFormat = .twelveHour
        first.clockShowsLabels = false
        var second = first
        second.clockFormat = .twentyFourHour
        second.clockShowsLabels = true
        #expect(first.project(source, at: now).worldClockOptions?.format == .twelveHour)
        #expect(first.project(source, at: now).worldClockOptions?.showsLabels == false)
        #expect(second.project(source, at: now).worldClockOptions?.format == .twentyFourHour)
        #expect(source.worldClockOptions == WorldClockOptions())
    }
}
