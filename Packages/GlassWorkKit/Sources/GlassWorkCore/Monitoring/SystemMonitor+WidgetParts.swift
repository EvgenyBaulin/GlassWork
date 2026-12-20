import Foundation

/// Pieces of the widget snapshot that come from one store each.
extension SystemMonitor {
    func addHistories(to snapshot: inout WidgetSnapshot, for kinds: Set<WidgetKind>, at date: Date) {
        if kinds.contains(.fans) {
            let since = date.addingTimeInterval(-600)
            snapshot.fanHistory = fanHistories.mapValues { history in
                history.points(in: .hour, now: date).filter { $0.date >= since }
            }
        }
        if kinds.contains(.macHealth) {
            snapshot.memoryHistory = histories[.memory]?.points(in: .hour, now: date)
            snapshot.memoryPressureHistory = histories[.memoryPressure]?.points(in: .hour, now: date)
        }
        // The history follows the menu bar's chosen sensor; the widget's figure is the CPU average.
        if kinds.contains(.temperature), temperatureSource == .averageCPU {
            snapshot.temperatureHistory = histories[.temperature]?.points(in: .hour, now: date)
        }
    }

    var widgetWeather: WidgetWeather {
        WidgetWeather(reports: weather.reports, isStale: weather.isStale, hasPlaces: !weather.places.isEmpty)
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
    /// Events, to-dos and the access state the calendar widgets need.
    func addAgenda(to snapshot: inout WidgetSnapshot) {
        snapshot.calendarOptions = agenda.calendarOptions
        snapshot.events = agenda.events
        snapshot.outlook = agenda.outlook
        let todos = WidgetTodoSummary.capped(agenda.todos)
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
        let candidates = averaged.sorted(by: .cpu).prefix(12) + averaged.sorted(by: .memory).prefix(12)
        var seen = Set<AppUsage.ID>()
        snapshot.topAppsAverages = candidates.filter { seen.insert($0.id).inserted }.map {
            ProcessUsage(pid: $0.pid, name: $0.name, cpu: $0.cpu, memory: $0.memory)
        }
    }

    /// The busiest processes and apps, by CPU and by memory, for Activity and Top Apps.
    func addRankings(to snapshot: inout WidgetSnapshot) {
        snapshot.processes = Array(processes.sorted { $0.cpu > $1.cpu }.prefix(12))
        snapshot.apps = apps.apps.sorted(by: .cpu).prefix(12).map {
            ProcessUsage(pid: $0.pid, name: $0.name, cpu: $0.cpu, memory: $0.memory)
        }
        snapshot.memoryApps = apps.apps.sorted(by: .memory).prefix(12).map {
            ProcessUsage(pid: $0.pid, name: $0.name, cpu: $0.cpu, memory: $0.memory)
        }
    }
}
