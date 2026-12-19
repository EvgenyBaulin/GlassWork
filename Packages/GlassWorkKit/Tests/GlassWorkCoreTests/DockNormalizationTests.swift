import Foundation
@testable import GlassWorkCore
import Testing

struct DockNormalizationTests {
    private let terminal = "/System/Applications/Utilities/Terminal.app"

    @Test(arguments: ["", "/"])
    func appPathsAreCanonicalAtCreationAndDecoding(suffix: String) throws {
        let app = DockApp(path: terminal + suffix, name: "Terminal")
        #expect(app.path == terminal)
        let json = "{\"path\":\"\(terminal + suffix)\",\"name\":\"Terminal\"}"
        let decoded = try JSONDecoder().decode(DockApp.self, from: Data(json.utf8))
        #expect(decoded.path == terminal)
        #expect(DockApp(path: "/System/Applications/Utilities/../Utilities/Terminal.app/", name: "Terminal") == app)
    }

    @Test(arguments: ["", "/"])
    func folderDropsAndAddToFolderUsePathIdentity(suffix: String) {
        let app = DockApp(path: terminal, name: "Terminal")
        let renamed = DockApp(path: terminal + suffix, name: "Another name")
        let folder = AppFolder(name: "Dev Tools", apps: [app])
        let items: [DockItem] = [.folder(folder), .app(renamed)]
        #expect(DockLayout.drop(renamed, into: folder, in: items) == items)
        #expect(DockLayout.drop(renamed, onto: app, in: [.app(app)]) == [.app(app)])
        #expect(AppFolder(name: "Dev Tools", apps: [app, renamed]).apps == [app])
    }

    @Test(arguments: ["", "/"])
    func systemDockImportAndDragPayloadsUseCanonicalPaths(suffix: String) {
        let apps = SystemDockApps.parse([
            ["tile-data": ["file-data": ["_CFURLString": "file://" + terminal + suffix]]],
        ])
        #expect(apps.map(\.path) == [terminal])
        #expect(DockDrag.parse(terminal + suffix).path == terminal)
        let id = UUID()
        let payload = DockDrag.payload(path: terminal + suffix, fromFolder: id)
        #expect(DockDrag.parse(payload).path == terminal)
        #expect(DockDrag.parse(payload).folder == id)
    }

    @Test func enablingADockMergesImportedPathForms() {
        var dock = DockSettings()
        let app = DockApp(path: terminal, name: "Terminal")
        dock.enable { [DockApp(path: terminal + "/", name: "Terminal"), app] }
        #expect(dock.items == [.app(.finder), .app(app)])
    }

    @Test func loadingMergesAppsAndSumsIndependentLaunchCountsIncludingPresets() throws {
        let json = """
        {"items":[
          {"app":{"_0":{"path":"\(terminal)/","name":"Terminal"}}},
          {"app":{"_0":{"path":"\(terminal)","name":"Other name"}}},
          {"folder":{"_0":{"name":"Dev Tools","sort":"mostUsed","apps":[
            {"path":"\(terminal)","name":"Terminal"},{"path":"\(terminal)/","name":"Other name"},
            {"path":"/Applications/Xcode.app","name":"Xcode"}],
            "launchCounts":{"\(terminal)":2,"\(terminal)/":3,"/Applications/Xcode.app":4}}}}],
          "presets":[{"id":"custom","folders":[{"name":"Dev Tools","apps":[
            {"path":"\(terminal)/","name":"Terminal"},{"path":"\(terminal)","name":"Other name"}],
            "launchCounts":{"\(terminal)":2,"\(terminal)/":3}}]}]}
        """
        let dock = try JSONDecoder().decode(DockSettings.self, from: Data(json.utf8))
        #expect(dock.items.compactMap { if case let .app(app) = $0 { app.path } else { nil } }
            == [DockApp.finder.path, terminal])
        let folder = try #require(dock.folders.first)
        #expect(folder.apps.count == 2)
        #expect(folder.launchCounts[terminal] == 5)
        #expect(folder.launchCounts[terminal + "/"] == nil)
        #expect(folder.sortedApps.first?.path == terminal)
        #expect(dock.presets.first?.folders.first?.apps.count == 1)
        #expect(dock.presets.first?.folders.first?.launchCounts == [terminal: 5])
        var second = dock
        second.normalize()
        #expect(second == dock)
    }

    @Test func missingFinderAndDisabledTrashAreRestoredAtTheEnds() throws {
        let json = #"{"showsTrash":false,"items":[{"widget":{"_0":"cpu"}}]}"#
        let dock = try JSONDecoder().decode(DockSettings.self, from: Data(json.utf8))
        #expect(dock.items == [.app(.finder), .widget(.cpu)])
        #expect(dock.showsTrash)
        let arrangement = DockArrangement(items: dock.items, iconSize: 48, length: 2000, showsTrash: dock.showsTrash)
        #expect(arrangement.slots.first == .item(.app(.finder)))
        #expect(arrangement.slots.last == .trash)
    }

    @Test func loadingMovesFinderOutOfAFolderAndMergesOtherCopies() throws {
        let path = DockApp.finder.path
        let json = """
        {"items":[{"widget":{"_0":"cpu"}},
          {"folder":{"_0":{"name":"Apps","apps":[{"path":"\(path)/","name":"Finder"}]}}},
          {"app":{"_0":{"path":"\(path)","name":"Finder"}}}]}
        """
        let dock = try JSONDecoder().decode(DockSettings.self, from: Data(json.utf8))
        #expect(dock.items.first == .app(.finder))
        #expect(dock.apps.filter(\.isFinder).count == 1)
        #expect(dock.folders.first?.apps.isEmpty == true)
    }

    @Test func finderCannotBeRemovedGroupedOrReplaced() {
        let app = DockApp(path: terminal, name: "Terminal")
        let folder = AppFolder(name: "Dev Tools", apps: [app])
        let items: [DockItem] = [.app(.finder), .app(app), .folder(folder)]
        #expect(DockLayout.removing(.app(.finder), from: items) == items)
        #expect(DockLayout.drop(.finder, onto: app, in: items) == items)
        #expect(DockLayout.drop(app, onto: .finder, in: items) == items)
        #expect(DockLayout.drop(.finder, into: folder, in: items) == items)
        #expect(DockLayout.replacing(.finder, with: folder, in: items) == items)
    }

    @Test func presetsKeepFinderFirstAndTrashLastEvenWhenFinderWasInsideAPresetFolder() {
        var dock = DockSettings()
        dock.items = [.widget(.cpu)]
        dock.showsTrash = false
        let preset = DockPreset(id: "custom", name: "Custom", widgets: [], folders: [
            AppFolder(name: "Apps", apps: [.finder, DockApp(path: terminal + "/", name: "Terminal")]),
        ])
        DockPresets.apply(preset, current: nil, to: &dock)
        #expect(dock.items.first == .app(.finder))
        #expect(dock.folders.first?.apps.map(\.path) == [terminal])
        #expect(dock.showsTrash)
        DockPresets.turnOff(current: preset, in: &dock)
        #expect(dock.items == [.app(.finder)])
        #expect(dock.showsTrash)
    }
}

@MainActor
struct DockSettingsMigrationTests {
    @Test func savingMigrationKeepsUnknownFieldsAndDoesNotCountOldPathsAgain() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "DockMigration-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = SettingsFile(url: directory.appending(path: "settings.json"))
        let path = "/System/Applications/Utilities/Terminal.app"
        let id = UUID()
        let json = """
        {"futureRoot":true,"dock":{"futureDock":{"value":42},"showsTrash":false,"items":[
        {"futureItem":1,"folder":{"_0":{"id":"\(id)","name":"Dev Tools","futureFolder":2,"apps":[
        {"path":"\(path)","name":"Terminal","futureApp":3},
        {"path":"\(path)/","name":"Terminal","anotherFutureApp":4}],
        "launchCounts":{"\(path)":2,"\(path)/":3}}}}]}}
        """
        try Data(json.utf8).write(to: file.url)
        let store = SettingsStore(file: file)
        store.update {
            $0.dock.items.removeAll { $0 == .app(.finder) }
            $0.dock.showsTrash = false
            $0.dock.iconSize = 64
        }
        #expect(store.settings.dock.items.first == .app(.finder))
        #expect(store.settings.dock.showsTrash)
        await store.flush()
        #expect(try file.load()?.dock.folders.first?.launchCounts == [path: 5])
        let object = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file.url)) as? [String: Any])
        let dock = try #require(object["dock"] as? [String: Any])
        #expect(object["futureRoot"] as? Bool == true)
        #expect((dock["futureDock"] as? [String: Int])?["value"] == 42)
        let items = try #require(dock["items"] as? [[String: Any]])
        let folderItem = try #require(items.first { $0["folder"] != nil })
        #expect(folderItem["futureItem"] as? Int == 1)
        let wrapper = try #require(folderItem["folder"] as? [String: Any])
        let folder = try #require(wrapper["_0"] as? [String: Any])
        #expect(folder["futureFolder"] as? Int == 2)
        let apps = try #require(folder["apps"] as? [[String: Any]])
        #expect(apps.count == 1)
        #expect(apps.first?["futureApp"] as? Int == 3)
        #expect(apps.first?["anotherFutureApp"] as? Int == 4)
        store.update { $0.dock.iconSize = 48 }
        await store.flush()
        #expect(try file.load()?.dock.folders.first?.launchCounts == [path: 5])
    }
}
