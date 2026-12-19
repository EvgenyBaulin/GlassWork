import Foundation
@testable import GlassWorkCore
import Testing

@MainActor
struct DockNormalizationEdgeTests {
    private let terminal = "/System/Applications/Utilities/Terminal.app"

    @Test func relativeAndMissingPathsUseStandardFileURLsWithoutRequiringAnInstalledApp() {
        for path in ["Applications/../Missing.app/", "/no-such-directory/Missing.app/", "/"] {
            let expected = URL(fileURLWithPath: path).standardizedFileURL.path(percentEncoded: false)
            let canonical = expected.count > 1 && expected.hasSuffix("/") ? String(expected.dropLast()) : expected
            let app = DockApp(path: path, name: "Missing")
            #expect(app.path == canonical)
            #expect(DockApp.normalizedPath(app.path) == app.path)
        }
    }

    @Test func assigningAPathAlsoNormalizesIt() {
        var app = DockApp(path: terminal, name: "Terminal")
        app.path = terminal + "/"
        #expect(app.path == terminal)
    }

    @Test func symlinkSpellingsStayStoredButFinderAliasesCannotBeRemoved() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "DockLinks-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let terminalAlias = directory.appending(path: "Terminal.app")
        let finderAlias = directory.appending(path: "Finder.app")
        try FileManager.default.createSymbolicLink(atPath: terminalAlias.path, withDestinationPath: terminal)
        try FileManager.default.createSymbolicLink(atPath: finderAlias.path, withDestinationPath: DockApp.finder.path)
        let alias = DockApp(path: terminalAlias.path + "/", name: "Terminal alias")
        #expect(alias.path == terminalAlias.standardizedFileURL.path)
        #expect(!alias.isFinder)
        #expect(DockLayout.uniqueApps([alias, DockApp(path: terminal, name: "Terminal")]).count == 2)
        let finder = DockApp(path: finderAlias.path + "/", name: "Finder")
        #expect(finder.isFinder)
        #expect(DockLayout.removing(.app(finder), from: [.app(finder)]) == [.app(finder)])
        var dock = DockSettings()
        dock.items = [.app(finder)]
        dock.normalize()
        #expect(dock.items == [.app(.finder)])
    }

    @Test func allPresetsAndTheirFoldersNormalizeIndependentlyIncludingScheduledPresets() throws {
        let json = """
        {"items":[],"followsSchedule":true,"schedule":[
          {"id":"00000000-0000-0000-0000-000000000001","presetID":"second","weekdays":[2],"minute":540}],
         "presets":[
          {"id":"first","folders":[{"name":"Tools","apps":[
            {"path":"\(terminal)/","name":"First"},{"path":"\(terminal)","name":"Duplicate"}],
            "launchCounts":{"\(terminal)":2,"\(terminal)/":3}}]},
          {"id":"second","folders":[{"name":"Tools","apps":[
            {"path":"\(terminal)","name":"Second"},{"path":"\(terminal)/","name":"Duplicate"}],
            "launchCounts":{"\(terminal)":7,"\(terminal)/":11}},
           {"name":"More tools","apps":[{"path":"\(terminal)/","name":"Third"}],
            "launchCounts":{"\(terminal)/":13}}]}]}
        """
        var dock = try JSONDecoder().decode(DockSettings.self, from: Data(json.utf8))
        #expect(dock.presets[0].folders[0].apps.map(\.name) == ["First"])
        #expect(dock.presets[0].folders[0].launchCounts == [terminal: 5])
        #expect(dock.presets[1].folders[0].apps.map(\.name) == ["Second"])
        #expect(dock.presets[1].folders.map(\.launchCounts) == [[terminal: 18], [terminal: 13]])
        let rule = try #require(dock.schedule.first)
        let preset = try #require(dock.presets.first { $0.id == rule.presetID })
        DockPresets.apply(preset, current: nil, to: &dock)
        #expect(dock.folders.map(\.launchCounts) == [[terminal: 18], [terminal: 13]])
        #expect(dock.folders.flatMap(\.apps).map(\.path) == [terminal, terminal])
        #expect(dock.items.first == .app(.finder))
        #expect(dock.showsTrash)
        #expect(try JSONDecoder().decode(DockSettings.self, from: JSONEncoder().encode(dock)) == dock)
    }

    @Test func settingsMutationsImportsUndoAndRedoKeepTheRequiredItems() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "DockRequired-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = SettingsFile(url: directory.appending(path: "settings.json"))
        let store = SettingsStore(file: file)
        store.update {
            $0.dock.items = [.widget(.cpu)]
            $0.dock.showsTrash = false
        }
        #expect(store.settings.dock.items == [.app(.finder), .widget(.cpu)])
        #expect(store.settings.dock.showsTrash)
        store.undo()
        #expect(store.settings.dock.items == [.app(.finder)])
        store.redo()
        #expect(store.settings.dock.items == [.app(.finder), .widget(.cpu)])
        var imported = AppSettings()
        imported.dock.items = []
        imported.dock.showsTrash = false
        store.replace(with: imported, backup: false)
        #expect(store.settings.dock.items == [.app(.finder)])
        #expect(store.settings.dock.showsTrash)
        await store.flush()
        #expect(try file.load() == store.settings)
    }
}
