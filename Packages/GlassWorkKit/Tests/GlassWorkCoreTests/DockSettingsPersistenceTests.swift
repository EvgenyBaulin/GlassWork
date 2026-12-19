import Foundation
@testable import GlassWorkCore
import Testing

@MainActor
struct DockSettingsPersistenceTests {
    @Test func loadAndNoOpUpdatesDoNotRewriteEvenAnOlderSettingsFile() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "DockNoRewrite-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = SettingsFile(url: directory.appending(path: "settings.json"))
        let original = Data(#"{"dock":{"items":[],"showsTrash":false},"futureRoot":true}"#.utf8)
        try original.write(to: file.url)
        let date = Date(timeIntervalSince1970: 1000)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: file.url.path)
        let store = SettingsStore(file: file)
        #expect(store.settings.dock.items == [.app(.finder)])
        #expect(store.settings.dock.showsTrash)
        store.update {
            $0.dock.items = []
            $0.dock.showsTrash = false
        }
        #expect(try Data(contentsOf: file.url) == original)
        #expect(try FileManager.default.attributesOfItem(atPath: file.url.path)[.modificationDate] as? Date == date)
        // The next real save persists the migration. Loading and saving that result is idempotent.
        store.update { $0.dock.iconSize = 64 }
        await store.flush()
        let migrated = try Data(contentsOf: file.url)
        let loaded = try #require(try file.load())
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: file.url.path)
        try file.save(loaded)
        #expect(try Data(contentsOf: file.url) == migrated)
        #expect(try FileManager.default.attributesOfItem(atPath: file.url.path)[.modificationDate] as? Date == date)
    }

    @Test func unknownKeysOnWidgetsSchedulesPresetsAndLegacyFoldersSurvive() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "DockUnknown-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = SettingsFile(url: directory.appending(path: "settings.json"))
        let path = "/missing/Terminal.app"
        let rule = UUID().uuidString.lowercased()
        let folderID = UUID().uuidString
        let json = """
        {"futureRoot":{"launchCounts":{"notAnApp":42}},"dock":{"items":[
          {"widget":{"_0":"cpu","futureWrapper":1},"futureItem":2},
          {"folder":{"_0":{"name":"Legacy","futureFolder":3,"apps":[]}}},
          {"hologram":{"_0":{"futureSetting":4}}}],
         "schedule":[{"id":"\(rule)","presetID":"custom","weekdays":[2],"minute":540,"futureRule":5}],
         "presets":[{"id":"custom","futurePreset":6,"folders":[
          {"id":"\(folderID)","name":"Tools","futureFolder":7,"apps":[
           {"path":"\(path)/","name":"Terminal","futureApp":8},
           {"path":"\(path)","name":"Duplicate","anotherFutureApp":9}],
           "launchCounts":{"\(path)":2,"\(path)/":3}}]}]}}
        """
        try Data(json.utf8).write(to: file.url)
        let loaded = try #require(try file.load())
        try file.save(loaded)
        let object = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file.url)) as? [String: Any])
        #expect((object["futureRoot"] as? NSDictionary)?["launchCounts"] as? [String: Int] == ["notAnApp": 42])
        let dock = try #require(object["dock"] as? [String: Any])
        let items = try #require(dock["items"] as? [[String: Any]])
        let widget = try #require(items.first { $0["widget"] != nil })
        #expect(widget["futureItem"] as? Int == 2)
        #expect((widget["widget"] as? [String: Any])?["futureWrapper"] as? Int == 1)
        let folder = try #require((items.first { $0["folder"] != nil }?["folder"] as? [String: Any])?["_0"]
            as? [String: Any])
        #expect(folder["futureFolder"] as? Int == 3)
        #expect(items.last?["hologram"] as? NSDictionary == ["_0": ["futureSetting": 4]] as NSDictionary)
        #expect((dock["schedule"] as? [[String: Any]])?.first?["futureRule"] as? Int == 5)
        let preset = try #require((dock["presets"] as? [[String: Any]])?.first)
        #expect(preset["futurePreset"] as? Int == 6)
        let presetFolder = try #require((preset["folders"] as? [[String: Any]])?.first)
        #expect(presetFolder["futureFolder"] as? Int == 7)
        #expect(presetFolder["launchCounts"] as? [String: Int] == [path: 5])
        let app = try #require((presetFolder["apps"] as? [[String: Any]])?.first)
        #expect(app["futureApp"] as? Int == 8)
        #expect(app["anotherFutureApp"] as? Int == 9)
        let once = try Data(contentsOf: file.url)
        try file.save(#require(try file.load()))
        #expect(try Data(contentsOf: file.url) == once)
        #expect(try file.load() == loaded)
    }
}
