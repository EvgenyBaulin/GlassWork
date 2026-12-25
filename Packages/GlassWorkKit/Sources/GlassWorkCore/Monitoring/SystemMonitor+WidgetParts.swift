import Foundation

/// Pieces of the widget snapshot that come from one store each.
extension SystemMonitor {
    func addHistories(to snapshot: inout WidgetSnapshot, for kinds: Set<WidgetKind>, at date: Date) {
        if kinds.contains(.fans) {
            let options = HardwareDisplayOptions(options: hardwareOptions[ModuleID.fans.rawValue] ?? [:])
            let since = date.addingTimeInterval(-(options.period ?? 600))
            snapshot.fanHistory = fanHistories.mapValues { history in
                history.points(in: .hour, now: date).filter { $0.date >= since }
            }
        }
        if kinds.contains(.macHealth) {
            snapshot.memoryHistory = histories[.memory]?.points(in: .hour, now: date)
            snapshot.memoryPressureHistory = histories[.memoryPressure]?.points(in: .hour, now: date)
        }
    }

    var widgetWeather: WidgetWeather {
        let reports = weather.places.compactMap(weather.report(for:))
        return WidgetWeather(reports: reports, isStale: weather.isStale, hasPlaces: !weather.places.isEmpty)
    }

    var widgetRates: WidgetRates {
        WidgetRates(
            quotes: rates.settings.ordered(rates.snapshot.quotes),
            updatedAt: rates.snapshot.updatedAt,
            isStale: rates.isStale,
            settings: rates.settings
        )
    }
}

extension SystemMonitor {
    /// Extra catalogs are written only for placed kinds and pass through the existing snapshot write gate.
    func addInstanceData(to snapshot: inout WidgetSnapshot, for kinds: Set<WidgetKind>) {
        guard !kinds.isDisjoint(with: [
            .upNext,
            .todayAtAGlance,
            .calendarMonth,
            .weather,
            .todo,
            .git,
            .containers,
            .devServers,
            .github,
            .githubReviews,
            .githubActions,
        ])
        else { return }
        var data = WidgetInstanceData()
        addDeveloperCatalog(to: &data, for: kinds)
        if !kinds.isDisjoint(with: [.upNext, .todayAtAGlance, .calendarMonth]) {
            data.calendars = agenda.calendars
            data.calendarEvents = agenda.widgetEvents
            data.month = agenda.widgetMonth
            data.loadedCalendarIDs = agenda.loadedWidgetCalendarIDs
            if kinds.contains(.calendarMonth) {
                let identifiers = Set(agenda.calendars.filter(agenda.calendarOptions.shows).map(\.id))
                snapshot.calendarEventDays = agenda.widgetMonth?.days(for: identifiers, at: snapshot.date)
            }
        }
        if kinds.contains(.todo) {
            data.reminderLists = agenda.reminderLists
            data.loadedReminderListIDs = agenda.loadedWidgetListIDs
            var counts: [String: Int] = [:]
            data.todoItems = Array(agenda.widgetTodos.filter { item in
                let id = item.listID ?? ""
                counts[id, default: 0] += 1
                return counts[id, default: 0] <= 128
            }.prefix(1024)).map { item in
                var result = item
                result.title = String(item.title.prefix(512))
                return result
            }
        }
        if kinds.contains(.weather) {
            let current = weather.currentPlace ?? WeatherPlace(
                id: WeatherPlace.currentLocationID, name: "", country: "", latitude: 0, longitude: 0
            )
            data.weatherPlaces = [current] + weather.settings.places
            if weather.widgetUsesCurrentLocation {
                data.currentWeather = weather.reports.first { $0.place.isCurrentLocation }
            }
        }
        snapshot.instanceData = data
    }

    /// Events, to-dos and the access state the calendar widgets need.
    func addAgenda(to snapshot: inout WidgetSnapshot) {
        snapshot.calendarOptions = agenda.calendarOptions
        snapshot.events = agenda.events
        snapshot.outlook = agenda.outlook
        snapshot.todoOptions = agenda.todoOptions
        snapshot.weatherOptions = weather.settings.options
        snapshot.worldClockOptions = worldClockOptions
        let items = agenda.todoOptions.filtered(agenda.todos, at: snapshot.date)
        let done = agenda.todoOptions.defaultFilter == .all ? agenda.todos.filter(\.isCompleted) : []
        let todos = WidgetTodoSummary.capped(items + done)
        snapshot.todos = todos.items
        snapshot.todoSummary = todos.summary
        snapshot.eventsAccess = agenda.eventsAccess
        snapshot.remindersAccess = agenda.remindersAccess
    }
}

extension SystemMonitor {
    public func addTopApps(options: TopAppsOptions, to snapshot: inout WidgetSnapshot) {
        snapshot.topAppsOptions = options
        snapshot.topAppsAverages = nil
        guard options.averageOver != .now else { return }
        let averaged = apps.averaged(over: options.averageOver, at: snapshot.date)
        let eligible = averaged
            .filter { !options.excluded.contains($0.bundleID ?? $0.name) && !options.excluded.contains($0.name) }
        let candidates = eligible.sorted(by: .cpu).prefix(64) + eligible.sorted(by: .memory).prefix(64)
        var seen = Set<AppUsage.ID>()
        snapshot.topAppsAverages = candidates.filter { seen.insert($0.id).inserted }.map {
            ProcessUsage(bundleID: $0.bundleID, pid: $0.pid, name: $0.name, cpu: $0.cpu, memory: $0.memory)
        }
    }

    /// The busiest processes and apps, by CPU and by memory, for Activity and Top Apps.
    func addRankings(to snapshot: inout WidgetSnapshot) {
        let options = TopAppsOptions(options: hardwareOptions[ModuleID.cpu.rawValue] ?? [:])
        var rawOptions = options
        rawOptions.normalizesCPU = false
        let cpu = rawOptions.project(processes, limit: 64)
        rawOptions.ranking = .memory
        let memory = rawOptions.project(processes, limit: 64)
        var seen = Set<Int32>()
        snapshot.processes = (cpu + memory).filter { seen.insert($0.pid).inserted }
        let appRows = apps.apps.map {
            ProcessUsage(bundleID: $0.bundleID, pid: $0.pid, name: $0.name, cpu: $0.cpu, memory: $0.memory)
        }
        rawOptions.ranking = .cpu
        snapshot.apps = rawOptions.project(appRows, limit: 128)
        rawOptions.ranking = .memory
        snapshot.memoryApps = rawOptions.project(appRows, limit: 128)
    }
}
