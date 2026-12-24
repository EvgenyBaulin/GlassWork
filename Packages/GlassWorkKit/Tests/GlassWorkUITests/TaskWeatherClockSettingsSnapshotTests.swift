import AppKit
@testable import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

@MainActor
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct TaskWeatherClockSettingsSnapshotTests {
    private static let now = sampleNow
    private nonisolated static let features = ["tasks", "weather", "clocks"]

    private var lists: [CalendarChoice] {
        [
            CalendarChoice(id: "home", title: "Tasks", account: "iCloud", color: "#3070FF"),
            CalendarChoice(id: "work", title: "Tasks", account: "Exchange", color: "#FF7030"),
        ]
    }

    private var cities: [WorldCity] {
        [WorldCity(name: "London", timeZone: "Europe/London"), WorldCity(name: "Tokyo", timeZone: "Asia/Tokyo")]
    }

    private var weather: WeatherSettings {
        var settings = WeatherSettings()
        settings.places = DataSamples.weather.weather?.reports.map(\.place) ?? []
        settings.options.temperature = .fahrenheit
        settings.options.wind = .milesPerHour
        settings.options.precipitation = .inches
        settings.options.hours = 3
        settings.options.days = 5
        settings.options.showsHumidity = false
        settings.options.showsPrecipitation = true
        return settings
    }

    func settings(feature: String, dark: Bool, russian: Bool, unavailable: Bool = false) {
        AppLocalization.$override.withValue(russian ? .russian : .english) {
            let view = content(feature: feature, unavailable: unavailable)
                .padding(24)
                .frame(width: 720, alignment: .top)
                // The host can be taller than the content; fill it so no transparent strips show.
                .frame(maxHeight: .infinity, alignment: .top)
                .background {
                    ZStack {
                        SetupWallpaper(angle: 135.80693)
                        MainChrome.windowFill
                    }
                }
                .environment(\.locale, Locale(identifier: russian ? "ru_RU" : "en_US"))
            snapshotPanel(
                view, name: "\(feature)-\(russian ? "ru" : "en")-\(unavailable ? "unavailable" : "options")",
                dark: dark, testName: "settings"
            )
        }
    }

    @ViewBuilder
    private func content(feature: String, unavailable: Bool) -> some View {
        switch feature {
        case "tasks":
            TodoSettingsContent(
                access: unavailable ? .denied : .granted, lists: unavailable ? [] : lists,
                values: .constant([
                    ItemOption.hiddenTodoLists: "home", ItemOption.todoDefaultFilter: "flagged",
                    "todoHorizon": "week", "todoMinimumPriority": "2", "todoRowLimit": "5", "todoShowList": "false",
                ]), showsAdvanced: true
            )
        case "weather":
            WeatherSettingsContent(
                settings: .constant(unavailable ? WeatherSettings() : weather),
                locationStatus: unavailable ? .denied : .ready, showsAdvanced: true, searchFailed: unavailable
            )
        default:
            WorldClockSettingsContent(
                cities: unavailable ? [] : cities,
                values: .constant(clockValues), showsAdvanced: true
            )
        }
    }

    private var clockValues: [String: String] {
        [
            "clockFormat": "twelveHour", "clockSeconds": "hide", "clockShowWorkingHours": "true",
            "clockLabel:Asia/Tokyo": "Office", "clockPrimaryCity": "Asia/Tokyo",
        ]
    }

    private var widgetData: WidgetSnapshot {
        var snapshot = DataSamples.weather
        snapshot.weatherOptions = weather.options
        if var reports = snapshot.weather?.reports {
            for index in reports.indices where !reports[index].hours.isEmpty {
                reports[index].hours[0].precipitation = 2.54
            }
            snapshot.weather?.reports = reports
        }
        snapshot.everyday.cities = cities
        snapshot.worldClockOptions = WorldClockOptions(options: clockValues)
        var data = WidgetInstanceData()
        data.weatherPlaces = snapshot.weather?.reports.map(\.place) ?? []
        data.reminderLists = lists
        data.loadedReminderListIDs = Set(lists.map(\.id))
        data.todoItems = [
            TodoItem(id: "home", title: "Groceries", listName: "Tasks", priority: 1, listID: "home"),
            TodoItem(
                id: "work",
                title: "Release notes",
                listName: "Tasks",
                due: Self.now.addingTimeInterval(-86400),
                priority: 1,
                listID: "work"
            ),
            TodoItem(
                id: "work2",
                title: "Review changes",
                listName: "Tasks",
                due: Self.now.addingTimeInterval(-172_800),
                priority: 5,
                listID: "work"
            ),
        ]
        snapshot.instanceData = data
        snapshot.remindersAccess = .granted
        snapshot.todoOptions = TodoOptions(options: [
            "todoShowDue": "false",
            "todoShowPriority": "false",
            "todoRowLimit": "3",
        ])
        return snapshot
    }

    func widget(feature: String, dark: Bool, russian: Bool) {
        let previous = RegionalFormat.settings
        defer { RegionalFormat.apply(previous) }
        var regional = RegionalSettings()
        regional.language = russian ? .russian : .english
        RegionalFormat.apply(regional)
        AppLocalization.$override.withValue(russian ? .russian : .english) {
            let snapshot = widgetData
            var selection = WidgetInstanceSelection()
            let kind: WidgetKind
            let size: WidgetSize
            switch feature {
            case "tasks":
                kind = .todo
                size = .large
                selection.todoListIDs = ["work"]
                selection.todoFilter = .overdue
            case "weather":
                kind = .weather
                size = .extraLarge
                selection.weatherCityID = snapshot.instanceData?.weatherPlaces.last?.id
            default:
                kind = .clock
                size = .medium
                selection.clockCityIDs = ["Asia/Tokyo", "Europe/London"]
                selection.clockShowsLabels = true
            }
            let projected = selection.project(snapshot, at: Self.now, kind: kind)
            widgetSnapshot(
                WidgetFace(kind: kind, size: size, snapshot: projected, now: Self.now, showsSeconds: false)
                    .environment(\.locale, Locale(identifier: russian ? "ru_RU" : "en_US")),
                size: size, dark: dark, named: "\(feature)-\(russian ? "ru" : "en")-\(dark ? "dark" : "light")",
                testName: "configuredWidgets"
            )
        }
    }

    @Test(arguments: features, [true, false])
    func englishSettings(feature: String, dark: Bool) { settings(feature: feature, dark: dark, russian: false) }

    @Test(arguments: features, [true, false])
    func englishUnavailable(feature: String, dark: Bool) {
        settings(feature: feature, dark: dark, russian: false, unavailable: true)
    }

    @Test(arguments: features, [true, false])
    func englishWidgets(feature: String, dark: Bool) { widget(feature: feature, dark: dark, russian: false) }
}

@MainActor
@Suite(
    .serialized,
    .enabled(if: AppLocalization.available.contains("ru")),
    .enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil)
)
struct TaskWeatherClockRussianSnapshotTests {
    @Test(arguments: ["tasks", "weather", "clocks"], [true, false])
    func settings(feature: String, dark: Bool) {
        TaskWeatherClockSettingsSnapshotTests().settings(feature: feature, dark: dark, russian: true)
    }

    @Test(arguments: ["tasks", "weather", "clocks"], [true, false])
    func unavailable(feature: String, dark: Bool) {
        TaskWeatherClockSettingsSnapshotTests().settings(feature: feature, dark: dark, russian: true, unavailable: true)
    }

    @Test(arguments: ["tasks", "weather", "clocks"], [true, false])
    func widgets(feature: String, dark: Bool) {
        TaskWeatherClockSettingsSnapshotTests().widget(feature: feature, dark: dark, russian: true)
    }
}
