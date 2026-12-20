import Foundation
@testable import GlassWorkCore
import Testing

struct IslandSettingsTests {
    @Test(arguments: ["{}", #"{"island":{}}"#, #"{"island":{"expandsOnHover":false}}"#])
    func oldSettingsKeepOpeningDefaults(json: String) throws {
        let value = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8)).island
        #expect(value == IslandSettings())
        #expect(value.openMode == .click)
        #expect(value.hoverDelay == IslandLifecycle.expandDelay)
        #expect(!value.automaticallyExpands)
        #expect(value.expandedDuration == 4)
        #expect(value.meetingLeadMinutes == 5)
    }

    @Test func oldHoverPreservesClickAndTheOriginalDelay() throws {
        let value = try decode(#"{"expandsOnHover":true,"miniWidgets":["cpu","future"],"eventDuration":"long"}"#)
        #expect(value.openMode == .hoverOrClick)
        #expect(value.hoverDelay == 0.3)
        #expect(value.miniWidgets.ids == ["cpu", "future"])
        #expect(value.eventDuration == .long)
    }

    @Test(arguments: IslandOpenMode.allCases)
    func explicitModeOverridesLegacySwitchAndRoundTrips(mode: IslandOpenMode) throws {
        var value = try decode(#"{"expandsOnHover":true}"#)
        value.openMode = mode
        value.automaticallyExpands = true
        value.expandedDuration = 12
        value.hoverDelay = 1.5
        value.compactMutedEvents = IslandMutedKinds([.copied])
        #expect(try JSONDecoder().decode(IslandSettings.self, from: JSONEncoder().encode(value)) == value)
        let explicit = try decode(#"{"openMode":"click","expandsOnHover":true}"#)
        #expect(explicit.openMode == .click)
    }

    @Test func invalidValuesFallBackAndNumericRangesAreBounded() throws {
        let value = try decode("""
        {"openMode":"future","hoverDelay":9,"expandedDuration":-1,
         "meetingLeadMinutes":100,"automaticallyExpands":"yes"}
        """)
        #expect(value.openMode == .click)
        #expect(value.hoverDelay == 1.5)
        #expect(value.expandedDuration == 1)
        #expect(value.meetingLeadMinutes == 60)
        #expect(!value.automaticallyExpands)
        let encoded = try JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as? [String: Any]
        #expect(encoded?["openMode"] as? String == "future")
        #expect(try decode(#"{"hoverDelay":"bad"}"#).hoverDelay == 0.3)
    }

    @Test func resetSaveReloadPreservesUnknownKeysAndClearsKnownOverrides() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = SettingsFile(url: directory.appending(path: "settings.json"))
        let json = """
        {"futureRoot":true,"island":{"futureSetting":{"x":42},"openMode":"hover",
         "eventDurations":{"charging":15,"futureKind":20},
         "eventPriorities":{"charging":-1,"futureKind":99}}}
        """
        try Data(json.utf8).write(to: file.url)
        var settings = try #require(try file.load())
        settings.island = IslandSettings()
        try file.save(settings)
        let loaded = try #require(try file.load())
        #expect(loaded.island.openMode == .click)
        #expect(loaded.island.eventDurations["charging"] == 0)
        #expect(loaded.island.eventPriorities["charging"] == IslandEventKind.charging.importance)
        #expect(loaded.island.eventDurations["futureKind"] == 20)
        #expect(loaded.island.eventPriorities["futureKind"] == 99)
        let object = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file.url)) as? [String: Any])
        let island = try #require(object["island"] as? [String: Any])
        #expect(object["futureRoot"] as? Bool == true)
        #expect((island["futureSetting"] as? [String: Int])?["x"] == 42)
    }

    @Test func resetClearsOptionalSourceOverridesInTheSavedJSON() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = SettingsFile(url: directory.appending(path: "settings.json"))
        var settings = AppSettings()
        settings.island.calendarIDs = ["work"]
        settings.island.weatherPlaceID = 42
        settings.island.deviceOptions[ItemOption.excludedDevices] = "AirPods"
        settings.island.quietApps = ["com.example.Player"]
        try file.save(settings)
        settings.island = IslandSettings()
        try file.save(settings)
        #expect(try file.load()?.island == IslandSettings())
    }

    private func decode(_ json: String) throws -> IslandSettings {
        try JSONDecoder().decode(IslandSettings.self, from: Data(json.utf8))
    }
}
