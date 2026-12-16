import Foundation

/// Pieces of the widget snapshot that come from one store each.
extension SystemMonitor {
    var widgetWeather: WidgetWeather {
        WidgetWeather(reports: weather.reports, isStale: weather.isStale, hasPlaces: !weather.places.isEmpty)
    }

    var widgetRates: WidgetRates {
        WidgetRates(quotes: rates.snapshot.quotes, updatedAt: rates.snapshot.updatedAt, isStale: rates.isStale)
    }
}

extension SystemMonitor {
    /// Events, to-dos and the access state the calendar widgets need.
    func addAgenda(to snapshot: inout WidgetSnapshot) {
        snapshot.events = agenda.events
        snapshot.outlook = agenda.outlook
        let todos = WidgetTodoSummary.capped(agenda.todos)
        snapshot.todos = todos.items
        snapshot.todoSummary = todos.summary
        snapshot.eventsAccess = agenda.eventsAccess
        snapshot.remindersAccess = agenda.remindersAccess
    }
}
