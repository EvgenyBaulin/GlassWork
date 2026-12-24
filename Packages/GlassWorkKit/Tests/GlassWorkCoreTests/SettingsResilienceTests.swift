import Foundation
@testable import GlassWorkCore
import Testing

struct SettingsResilienceTests {
    static let sections = [
        "hiding", "alerts", "widgets", "personalWidgets", "dock", "weather", "rates", "updates",
        "clipboard", "fans", "charging", "windowTiles", "hub", "island", "shortcuts", "regional",
        "detachedPanels",
    ]
    static let optionalKeys = sections + [
        "version", "modules", "numberStyle", "welcomeCompleted", "keepsDiagnosticLog", "showsInDock",
        "sessionRestore",
    ]
    static let resilient = [
        "fans", "charging", "windowTiles", "personalWidgets", "hub", "shortcuts", "island", "regional",
        "detachedPanels", "sessionRestore",
    ]

    @Test(arguments: optionalKeys, [false, true])
    func absentAndNullSectionsUseMigrationDefaults(key: String, explicitNull: Bool) throws {
        let decoder = JSONDecoder()
        let baseline = try decoder.decode(AppSettings.self, from: Data("{}".utf8))
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(baseline)) as? [String: Any])
        if explicitNull { object[key] = NSNull() } else { object.removeValue(forKey: key) }
        let data = try JSONSerialization.data(withJSONObject: object)
        #expect(try decoder.decode(AppSettings.self, from: data) == baseline)
    }

    @Test(arguments: resilient, ["false", "42", "[]", "\"broken\""])
    func corruptOptionalSectionKeepsOtherPreferences(key: String, fragment: String) throws {
        let json = "{\"\(key)\":\(fragment),\"showsInDock\":false,\"version\":7}"
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        #expect(!settings.showsInDock)
        #expect(settings.version == 7)
        let expected = try JSONDecoder().decode(
            AppSettings.self,
            from: Data("{\"showsInDock\":false,\"version\":7}".utf8)
        )
        #expect(settings == expected)
    }

    @Test(arguments: sections, ["null", "[1,true,\"future\"]", "{\"nested\":{\"flag\":true}}"])
    func savesPreserveUnknownSectionFields(section: String, fragment: String) throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = SettingsFile(url: directory.appending(path: "settings.json"))
        let encoded = try JSONEncoder().encode(AppSettings())
        var object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        var nested = try #require(object[section] as? [String: Any])
        let future = try JSONSerialization.jsonObject(with: Data(fragment.utf8), options: .fragmentsAllowed)
        nested["futurePreference"] = future
        object[section] = nested
        try JSONSerialization.data(withJSONObject: object).write(to: file.url)
        for version in [2, 3] {
            var settings = try #require(try file.load())
            settings.version = version
            try file.save(settings)
            let saved = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file.url)) as? [String: Any])
            let savedSection = try #require(saved[section] as? [String: Any])
            let kept = try #require(savedSection["futurePreference"])
            #expect(NSDictionary(dictionary: ["value": kept]) == NSDictionary(dictionary: ["value": future]))
            let reloaded = try #require(try file.load())
            #expect(reloaded.version == version)
        }
    }

    @Test(arguments: ["", "{", "[]", "null", "true", "{\"version\":\"one\"}"])
    func malformedFilesReportErrorsWithoutOverwriting(text: String) throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = SettingsFile(url: directory.appending(path: "settings.json"))
        let data = Data(text.utf8)
        try data.write(to: file.url)
        #expect(throws: (any Error).self) { try file.load() }
        #expect(try Data(contentsOf: file.url) == data)
    }

    @Test func nonDirectoryParentReportsSaveFailure() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let blocker = directory.appending(path: "blocked")
        try Data("keep".utf8).write(to: blocker)
        let file = SettingsFile(url: blocker.appending(path: "settings.json"))
        #expect(try file.load() == nil)
        #expect(throws: (any Error).self) { try file.save(AppSettings()) }
        #expect(try String(contentsOf: blocker, encoding: .utf8) == "keep")
    }

    private func temporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }
}
