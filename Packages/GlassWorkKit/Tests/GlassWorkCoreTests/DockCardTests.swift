import Foundation
@testable import GlassWorkCore
import Testing

struct DockCardTests {
    @Test func oldSettingsKeepActions() throws {
        let dock = try JSONDecoder().decode(DockSettings.self, from: Data("{}".utf8))
        #expect(dock.cardOptions(for: .timers) == DockCardOptions())
        let partial = try JSONDecoder().decode(DockCardOptions.self, from: Data("{}".utf8))
        #expect(partial == DockCardOptions())
        #expect(DockWidgetClick.resolve(.timers, context: .init(), at: .now) == .perform(.startTimer(seconds: 1500)))
    }

    @Test func inheritanceAndIndependentActions() {
        var dock = DockSettings()
        var options = DockCardOptions()
        options.timerMinutes = 7
        dock.cardOptions[ModuleID.timers.rawValue] = options
        #expect(dock.cardOptions(for: .timers).timerMinutes == 25)
        options.usesSharedSettings = false
        dock.cardOptions[ModuleID.timers.rawValue] = options
        var context = DockWidgetContext()
        context.cardOptions = dock.cardOptions(for: .timers)
        #expect(DockWidgetClick.resolve(.timers, context: context, at: .now) == .perform(.startTimer(seconds: 420)))
        #expect(dock.cardOptions(for: .calendar) == DockCardOptions())
        context.cardOptions.opensCardOnClick = true
        #expect(DockWidgetClick.resolve(.timers, context: context, at: .now) == .showCard)
        dock.cardOptions[ModuleID.timers.rawValue] = DockCardOptions()
        #expect(dock.cardOptions(for: .timers) == DockCardOptions())
    }

    @Test func timerMinutesAreClamped() throws {
        for (stored, expected) in [(0, 1), (99999, 1440)] {
            let data = Data("{\"timerMinutes\":\(stored)}".utf8)
            let options = try JSONDecoder().decode(DockCardOptions.self, from: data)
            #expect(options.timerMinutes == expected)
        }
    }

    @Test func resetSaveReloadPreservesUnknownFields() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "DockCard-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let jsonText = """
        {"dock":{"cardOptions":{
          "timers":{"usesSharedSettings":false,"timerMinutes":7,"opensCardOnClick":true,"future":9},
          "futureModule":{"future":2}}}}
        """
        try Data(jsonText.utf8).write(to: url)
        let file = SettingsFile(url: url)
        var settings = try #require(try file.load())
        #expect(settings.dock.cardOptions(for: .timers).timerMinutes == 7)
        settings.dock.cardOptions[ModuleID.timers.rawValue] = DockCardOptions()
        try file.save(settings)
        let loaded = try #require(try file.load())
        #expect(loaded.dock.cardOptions(for: .timers) == DockCardOptions())
        let saved = try Data(contentsOf: url)
        let json = try #require(try JSONSerialization.jsonObject(with: saved) as? [String: Any])
        let dock = try #require(json["dock"] as? [String: Any])
        let cards = try #require(dock["cardOptions"] as? [String: [String: Any]])
        #expect(cards["timers"]?["future"] as? Int == 9)
        #expect(cards["futureModule"]?["future"] as? Int == 2)
    }
}

extension DockCardTests {
    @Test func previewProjectionDoesNotChangeSharedSources() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var snapshot = WidgetSnapshot(date: now)
        snapshot.everyday.cities = [
            WorldCity(name: "London", timeZone: "Europe/London"),
            WorldCity(name: "Tokyo", timeZone: "Asia/Tokyo"),
        ]
        var selected = WidgetInstanceSelection()
        selected.clockCityIDs = ["Asia/Tokyo"]
        let preview = selected.project(snapshot, at: now)
        #expect(preview.everyday.cities.map(\.name) == ["Tokyo"])
        #expect(snapshot.everyday.cities.count == 2)
        #expect(WidgetInstanceSelection().project(snapshot, at: now) == snapshot)
        selected.clockCityIDs = ["missing"]
        #expect(selected.project(snapshot, at: now) == snapshot)
    }
}

extension DockCardTests {
    @Test func sharedActionsFollowChangesAndReset() throws {
        var settings = AppSettings()
        settings.dock.sharedCardActions.timerMinutes = 12
        #expect(settings.dock.cardOptions(for: .timers).timerMinutes == 12)
        var own = DockCardOptions()
        own.usesSharedSettings = false
        own.timerMinutes = 7
        settings.dock.cardOptions[ModuleID.timers.rawValue] = own
        settings.dock.sharedCardActions.timerMinutes = 9
        #expect(settings.dock.cardOptions(for: .timers).timerMinutes == 7)
        settings.dock.cardOptions[ModuleID.timers.rawValue] = DockCardOptions()
        let copy = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))
        #expect(copy.dock.cardOptions(for: .timers).timerMinutes == 9)
        var context = DockWidgetContext()
        context.cardOptions = copy.dock.cardOptions(for: .timers)
        #expect(DockWidgetClick.resolve(.timers, context: context, at: .now) == .perform(.startTimer(seconds: 540)))
    }
}

extension DockCardTests {
    @Test func presetsKeepCardOverrides() {
        var dock = DockSettings()
        var own = DockCardOptions()
        own.usesSharedSettings = false
        own.timerMinutes = 7
        dock.cardOptions[ModuleID.timers.rawValue] = own
        let preset = DockPreset(id: "custom", name: "Custom", widgets: [.timers], folders: [])
        DockPresets.apply(preset, current: nil, to: &dock)
        #expect(dock.cardOptions(for: .timers).timerMinutes == 7)
        #expect(dock.widgets.contains(.timers))
        DockPresets.turnOff(current: preset, in: &dock)
        #expect(dock.cardOptions(for: .timers).timerMinutes == 7)
    }
}
