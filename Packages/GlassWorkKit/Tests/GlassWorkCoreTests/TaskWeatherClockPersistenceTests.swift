import Foundation
@testable import GlassWorkCore
import Testing

struct TaskWeatherClockPersistenceTests {
    private let original = ##"""
    {
      "futureRoot": true,
      "modules": [
        {"id":"todos","mode":"hubOnly","style":"figure","futureModule":{"value":7},
         "options":{"todoHorizon":"week","todoMinimumPriority":"3","todoShowDue":"false",
                    "todoNewItemList":"removed","hiddenTodoLists":"old","futureOption":"keep"}},
        {"id":"worldClocks","mode":"hubOnly","style":"figure","futureModule":8,
         "options":{"clockFormat":"twelveHour","clockPrimaryCity":"Asia/Tokyo",
                    "clockLabel:Asia/Tokyo":"Office","futureClock":"keep"}}
      ],
      "weather": {
        "futureWeather":9,
        "options":{"temperature":"fahrenheit","wind":"knots","showsUV":false,"futureAppearance":10},
        "places":[
          {"id":42,"name":"Tokyo","country":"Japan","latitude":35,"longitude":139,"futurePlace":"keep"},
          {"id":43,"name":"London","country":"UK","latitude":51,"longitude":0,"futurePlace":"remove"}
        ]
      }
    }
    """##

    @Test func resetSaveReloadPreservesUnknownModuleAndWeatherFields() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = SettingsFile(url: folder.appending(path: "settings.json"))
        try Data(original.utf8).write(to: file.url)
        var settings = try #require(try file.load())
        #expect(TodoOptions(options: settings.module(.todos)?.options ?? [:]).horizon == .week)
        #expect(WorldClockOptions(options: settings.module(.worldClocks)?.options ?? [:]).primaryCityID == "Asia/Tokyo")
        settings.update(.todos) { $0.options = TodoOptions.resetting($0.options) }
        settings.update(.worldClocks) { $0.options = WorldClockOptions.resetting($0.options) }
        settings.weather.options = WeatherOptions()
        settings.weather.places.removeAll { $0.id == 43 }
        settings.weather.places[0].name = "東京"
        try file.save(settings)
        let reloaded = try #require(try file.load())
        #expect(TodoOptions(options: reloaded.module(.todos)?.options ?? [:]) == TodoOptions())
        #expect(WorldClockOptions(options: reloaded.module(.worldClocks)?.options ?? [:]) == WorldClockOptions())
        #expect(reloaded.weather.options == WeatherOptions())
        #expect(reloaded.weather.places.map(\.id) == [42])
        try verifyUnknownFields(file.url)
        try file.save(reloaded)
        #expect(try file.load() == reloaded)
    }

    private func verifyUnknownFields(_ url: URL) throws {
        let object = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        #expect(object["futureRoot"] as? Bool == true)
        let modules = try #require(object["modules"] as? [[String: Any]])
        let tasks = try #require(modules.first { $0["id"] as? String == "todos" })
        #expect((tasks["futureModule"] as? [String: Int])?["value"] == 7)
        #expect((tasks["options"] as? [String: String])?["futureOption"] == "keep")
        let clocks = try #require(modules.first { $0["id"] as? String == "worldClocks" })
        #expect(clocks["futureModule"] as? Int == 8)
        #expect((clocks["options"] as? [String: String])?["futureClock"] == "keep")
        #expect((clocks["options"] as? [String: String])?["clockLabel:Asia/Tokyo"] == nil)
        let weather = try #require(object["weather"] as? [String: Any])
        #expect(weather["futureWeather"] as? Int == 9)
        let options = try #require(weather["options"] as? [String: Any])
        #expect(options["futureAppearance"] as? Int == 10)
        #expect(options["temperature"] is NSNull)
        let places = try #require(weather["places"] as? [[String: Any]])
        #expect(places.count == 1)
        #expect(places[0]["futurePlace"] as? String == "keep")
    }

    @Test func weatherOptionsAndCityOrderRoundTrip() throws {
        var settings = AppSettings()
        settings.weather.places = [
            WeatherPlace(id: 3, name: "London", country: "UK", latitude: 51, longitude: 0),
            WeatherPlace(id: 2, name: "Tokyo", country: "Japan", latitude: 35, longitude: 139),
        ]
        settings.weather.options.temperature = .celsius
        settings.weather.options.wind = .milesPerHour
        settings.weather.options.precipitation = .inches
        settings.weather.options.showsFeelsLike = false
        settings.weather.options.showsHumidity = false
        settings.weather.options.showsWind = false
        settings.weather.options.showsUV = false
        settings.weather.options.showsPrecipitation = true
        settings.weather.options.hours = 3
        settings.weather.options.days = 5
        let decoded = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))
        #expect(decoded == settings)
        #expect(decoded.weather.places.map(\.id) == [3, 2])
    }

    @Test func reminderEntityQueriesUseSnapshotIDsAndAccounts() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = SnapshotStore(directory: folder)
        var snapshot = WidgetSnapshot(date: .now)
        var data = WidgetInstanceData()
        data.reminderLists = [
            CalendarChoice(id: "one", title: "Tasks", account: "iCloud", color: "#3070FF"),
            CalendarChoice(id: "two", title: "Tasks", account: "Exchange", color: "#FF7030"),
        ]
        snapshot.instanceData = data
        try store.write(snapshot, for: WidgetSnapshot.key)
        let query = WidgetTodoListQuery(store: store)
        let choices = try await query.suggestedEntities()
        #expect(choices.map(\.id) == ["one", "two"])
        #expect(choices.map(\.detail) == ["iCloud", "Exchange"])
        let selected = try await query.entities(for: ["two", "deleted"])
        #expect(selected.map(\.id) == ["two", "deleted"])
        #expect(selected.last?.isUnavailable == true)
    }
}
