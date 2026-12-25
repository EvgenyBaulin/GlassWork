import Foundation
@testable import GlassWorkCore
import Testing

/// Hand edits of settings.json, by every way an editor can save.
@MainActor
struct SettingsWatchTests {
    private func file() -> SettingsFile {
        SettingsFile(url: temporaryFolder().appending(path: "settings.json"))
    }

    private func encoded(_ change: (inout AppSettings) -> Void) throws -> Data {
        var settings = AppSettings()
        change(&settings)
        return try JSONEncoder().encode(settings)
    }

    /// What `nano` and `open(path, "w")` do: the same file, cut to nothing and written again.
    private func writeInPlace(_ data: Data, to url: URL) throws {
        let handle = try FileHandle(forWritingTo: url)
        try handle.truncate(atOffset: 0)
        try handle.write(contentsOf: data)
        try handle.close()
    }

    /// The store hears about changes on the main queue, so the test has to let go of it while waiting.
    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0 ..< 200 {
            if condition() {
                return
            }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    @Test func anInPlaceWriteIsPickedUp() async throws {
        let file = file()
        try file.save(AppSettings())
        let store = SettingsStore(file: file)

        try writeInPlace(encoded { $0.numberStyle = .precise }, to: file.url)
        try await waitUntil { store.settings.numberStyle == .precise }

        #expect(store.settings.numberStyle == .precise)
    }

    /// The store saves by replacing the file, which leaves a watch on the old file looking at nothing.
    @Test func anInPlaceWriteIsPickedUpAfterTheStoreSavedItself() async throws {
        let file = file()
        try file.save(AppSettings())
        let store = SettingsStore(file: file)
        store.update { $0.keepsDiagnosticLog = true }
        await store.flush()

        try writeInPlace(encoded { $0.numberStyle = .precise }, to: file.url)
        try await waitUntil { store.settings.numberStyle == .precise }

        #expect(store.settings.numberStyle == .precise)
    }

    @Test func manyInPlaceWritesKeepWorking() async throws {
        let file = file()
        try file.save(AppSettings())
        let store = SettingsStore(file: file)

        for round in 1 ... 3 {
            let seconds = 5 + round
            try writeInPlace(encoded { $0.hiding.autoHideSeconds = seconds }, to: file.url)
            try await waitUntil { store.settings.hiding.autoHideSeconds == seconds }
            #expect(store.settings.hiding.autoHideSeconds == seconds)
            store.update { $0.update(.gpu) { $0.options["round"] = String(round) } }
            await store.flush()
        }
    }

    @Test func anAtomicReplaceIsStillPickedUp() async throws {
        let file = file()
        try file.save(AppSettings())
        let store = SettingsStore(file: file)

        try encoded { $0.numberStyle = .precise }.write(to: file.url, options: .atomic)
        try await waitUntil { store.settings.numberStyle == .precise }

        #expect(store.settings.numberStyle == .precise)
    }

    @Test func aFileCreatedAfterLaunchIsWatchedToo() async throws {
        let file = file()
        let store = SettingsStore(file: file)
        try FileManager.default.createDirectory(
            at: file.url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try file.save(AppSettings())
        try await Task.sleep(for: .milliseconds(100))

        try writeInPlace(encoded { $0.numberStyle = .precise }, to: file.url)
        try await waitUntil { store.settings.numberStyle == .precise }

        #expect(store.settings.numberStyle == .precise)
    }

    @Test func aBrokenEditKeepsTheSettingsAndSaysSo() async throws {
        let file = file()
        try file.save(AppSettings())
        let store = SettingsStore(file: file)
        store.update { $0.numberStyle = .precise }
        await store.flush()

        try writeInPlace(Data("{ not json".utf8), to: file.url)
        try await waitUntil { store.lastError != nil }

        #expect(store.lastError != nil)
        #expect(store.settings.numberStyle == .precise)
    }

    @Test func fixingABrokenEditClearsTheError() async throws {
        let file = file()
        try file.save(AppSettings())
        let store = SettingsStore(file: file)
        try writeInPlace(Data("{ not json".utf8), to: file.url)
        try await waitUntil { store.lastError != nil }

        try writeInPlace(encoded { $0.numberStyle = .precise }, to: file.url)
        try await waitUntil { store.lastError == nil }

        #expect(store.lastError == nil)
        #expect(store.settings.numberStyle == .precise)
    }

    /// Other parts of the app create and delete files next to settings.json, and each such event makes
    /// the store read the file again while a change may still be waiting to be saved.
    private func touchSibling(of file: SettingsFile) async throws {
        let sibling = file.url.deletingLastPathComponent().appending(path: "dock-takeover.marker")
        try Data("1".utf8).write(to: sibling)
        try await Task.sleep(for: .milliseconds(100))
        try FileManager.default.removeItem(at: sibling)
        try await Task.sleep(for: .milliseconds(200))
    }

    private func dockEnabledFile() throws -> SettingsFile {
        let file = file()
        var settings = AppSettings()
        settings.dock.isEnabled = true
        try file.save(settings)
        return file
    }

    @Test func aSiblingFileEventDoesNotRevertAPendingChange() async throws {
        let file = try dockEnabledFile()
        let store = SettingsStore(file: file)
        store.saveDelay = .seconds(2)

        store.update { $0.dock.isEnabled = false }
        try await touchSibling(of: file)
        await store.flush()

        #expect(!store.settings.dock.isEnabled)
        #expect(try file.load()?.dock.isEnabled == false)
    }

    @Test func aSiblingFileEventKeepsAChangeMadeAfterAHandEdit() async throws {
        let file = try dockEnabledFile()
        let store = SettingsStore(file: file)
        var edited = try #require(try file.load())
        edited.numberStyle = .precise
        try writeInPlace(JSONEncoder().encode(edited), to: file.url)
        try await waitUntil { store.settings.numberStyle == .precise }
        store.saveDelay = .seconds(2)

        store.update { $0.dock.isEnabled = false }
        try await touchSibling(of: file)
        await store.flush()

        #expect(!store.settings.dock.isEnabled)
        #expect(store.settings.numberStyle == .precise)
        #expect(try file.load()?.dock.isEnabled == false)
        #expect(try file.load()?.numberStyle == .precise)
    }

    @Test func aHandEditWinsOverAPendingChange() async throws {
        let file = try dockEnabledFile()
        let store = SettingsStore(file: file)
        store.saveDelay = .seconds(30)
        store.update { $0.dock.isEnabled = false }

        var edited = try #require(try file.load())
        edited.numberStyle = .precise
        try writeInPlace(JSONEncoder().encode(edited), to: file.url)
        try await waitUntil { store.settings.numberStyle == .precise }
        await store.flush()

        #expect(store.settings.dock.isEnabled)
        #expect(store.settings.numberStyle == .precise)
        #expect(try file.load() == edited)
    }

    /// A read whose result was thrown away must not hide the edit from the next read.
    @Test func aHandEditIsReturnedUntilItIsAccepted() async throws {
        let file = try dockEnabledFile()
        let persistence = makePersistence(file)
        #expect(try await persistence.loadExternal() == nil)

        try writeInPlace(encoded { $0.numberStyle = .precise }, to: file.url)
        #expect(try await persistence.loadExternal()?.settings.numberStyle == .precise)
        let read = try #require(try await persistence.loadExternal())
        #expect(read.settings.numberStyle == .precise)
        await persistence.accept(read.data)
        #expect(try await persistence.loadExternal() == nil)
    }

    /// A later read that was dropped must not be marked as applied by accepting an earlier one.
    @Test func acceptingAReadDoesNotAcceptALaterOne() async throws {
        let file = try dockEnabledFile()
        let persistence = makePersistence(file)

        try writeInPlace(encoded { $0.numberStyle = .precise }, to: file.url)
        let first = try #require(try await persistence.loadExternal())
        try writeInPlace(encoded { $0.hiding.autoHideSeconds = 9 }, to: file.url)
        _ = try await persistence.loadExternal()
        await persistence.accept(first.data)

        #expect(try await persistence.loadExternal()?.settings.hiding.autoHideSeconds == 9)
    }

    // MARK: Quitting

    /// Quitting asks whether a save is pending and waits for it.
    @Test func flushingWritesThePendingChange() async throws {
        let file = file()
        let store = SettingsStore(file: file)
        #expect(!store.hasUnsavedChanges)

        store.update { $0.numberStyle = .precise }
        #expect(store.hasUnsavedChanges)
        await store.flush()

        #expect(!store.hasUnsavedChanges)
        #expect(try file.load()?.numberStyle == .precise)
    }

    // MARK: Clearing a choice, and rows of a newer version

    private func object(at url: URL) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    }

    @Test func aClearedChoiceStaysClearedAfterReloading() throws {
        let file = file()
        var settings = AppSettings()
        settings.dock.activePreset = "developer"
        settings.dock.schedule = [DockPresetRule(presetID: "developer", minute: 540)]
        settings.island.calendarIDs = ["work"]
        settings.island.weatherPlaceID = 7
        settings.rates.decimalPlaces = 2
        settings.rates.barPair = RatePair(base: "EUR", quote: "USD")
        try file.save(settings)

        settings.dock.activePreset = nil
        settings.dock.schedule[0].presetID = nil
        settings.island.calendarIDs = nil
        settings.island.weatherPlaceID = nil
        settings.rates.decimalPlaces = nil
        settings.rates.barPair = nil
        try file.save(settings)

        let loaded = try #require(try file.load())
        #expect(loaded.dock.activePreset == nil)
        #expect(loaded.dock.schedule.map(\.presetID) == [nil])
        #expect(loaded.island.calendarIDs == nil)
        #expect(loaded.island.weatherPlaceID == nil)
        #expect(loaded.rates.decimalPlaces == nil)
        #expect(loaded.rates.barPair == nil)
    }

    @Test func aRemovedDictionaryEntryStaysRemovedAfterReloading() throws {
        let file = file()
        var settings = AppSettings()
        settings.dock.cardOptions = ["cpu": DockCardOptions(), "memory": DockCardOptions()]
        settings.rates.pairDecimals = ["EUR-USD": 2]
        let display = DisplayInfo(id: 1, name: "Built-in", visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 900))
        settings.detachedPanels.remember(.cpu, frame: display.visibleFrame, on: display, at: .distantPast)
        try file.save(settings)

        settings.dock.cardOptions["memory"] = nil
        settings.rates.pairDecimals = [:]
        settings.detachedPanels = DetachedPanelMemory()
        try file.save(settings)

        let loaded = try #require(try file.load())
        #expect(loaded.dock.cardOptions.keys.sorted() == ["cpu"])
        #expect(loaded.rates.pairDecimals.isEmpty)
        #expect(loaded.detachedPanels.records.isEmpty)
    }

    @Test func unknownKeysSurviveInsideDictionaryValuesAndAtTheTop() throws {
        let file = file()
        var settings = AppSettings()
        settings.dock.cardOptions = ["cpu": DockCardOptions()]
        try file.save(settings)
        var json = try object(at: file.url)
        json["fromTheFuture"] = 1
        var dock = try #require(json["dock"] as? [String: Any])
        var cards = try #require(dock["cardOptions"] as? [String: [String: Any]])
        cards["cpu"]?["extra"] = 3
        dock["cardOptions"] = cards
        json["dock"] = dock
        try JSONSerialization.data(withJSONObject: json).write(to: file.url)

        settings = try #require(try file.load())
        settings.dock.cardOptions["cpu"]?.timerMinutes = 30
        try file.save(settings)

        let saved = try object(at: file.url)
        let row = ((saved["dock"] as? [String: Any])?["cardOptions"] as? [String: [String: Any]])?["cpu"]
        #expect(saved["fromTheFuture"] as? Int == 1)
        #expect(row?["extra"] as? Int == 3)
        #expect(row?["timerMinutes"] as? Int == 30)
    }

    @Test func modulesOfANewerVersionSurviveSaving() throws {
        let file = file()
        try file.save(AppSettings())
        var json = try object(at: file.url)
        var modules = try #require(json["modules"] as? [[String: Any]])
        modules.insert(["id": "fromTheFuture", "mode": "menuBar", "style": "figure", "extra": 3], at: 1)
        json["modules"] = modules
        try JSONSerialization.data(withJSONObject: json).write(to: file.url)

        var settings = try #require(try file.load())
        settings.numberStyle = .precise
        try file.save(settings)
        settings.numberStyle = .compact
        try file.save(settings)

        let rows = try #require(try object(at: file.url)["modules"] as? [[String: Any]])
        let kept = rows.filter { $0["id"] as? String == "fromTheFuture" }
        #expect(kept.count == 1)
        #expect(kept.first?["extra"] as? Int == 3)
        #expect(rows.count == settings.modules.count + 1)
    }

    // MARK: A file that cannot be read

    private func makePersistence(_ file: SettingsFile) -> SettingsPersistence {
        let folder = file.url.deletingLastPathComponent().appending(path: "Backups")
        return SettingsPersistence(file: file, backups: SettingsBackups(directory: folder))
    }

    private func brokenFile(_ text: String = "{ \"numberStyle\": \"precise\",, }") throws -> SettingsFile {
        let file = file()
        try file.save(AppSettings())
        try writeInPlace(Data(text.utf8), to: file.url)
        return file
    }

    @Test func aFileBrokenAtLaunchIsCopiedAndNotSavedOver() async throws {
        let file = try brokenFile()
        let original = try Data(contentsOf: file.url)
        let store = SettingsStore(file: file)

        store.update { $0.keepsDiagnosticLog = true }
        await store.flush()
        store.update { $0.numberStyle = .precise }
        await store.flush()

        #expect(store.isFileUnreadable)
        #expect(store.lastError != nil)
        #expect(try Data(contentsOf: file.url) == original)
        let copies = store.backups.brokenCopies()
        #expect(copies.count == 1)
        #expect(try copies.first.map { try Data(contentsOf: $0) } == original)
        #expect(store.backups.list().isEmpty)
    }

    @Test func aBrokenEditIsNotSavedOverByTheNextChange() async throws {
        let file = file()
        try file.save(AppSettings())
        let store = SettingsStore(file: file)
        store.saveDelay = .zero
        let broken = Data("{ not json".utf8)

        try writeInPlace(broken, to: file.url)
        store.update { $0.keepsDiagnosticLog = true }
        await store.flush()
        try await waitUntil { store.isFileUnreadable }

        #expect(store.isFileUnreadable)
        #expect(try Data(contentsOf: file.url) == broken)
    }

    @Test func resetReplacesABrokenFile() async throws {
        let file = try brokenFile()
        let store = SettingsStore(file: file)

        store.replace(with: AppSettings(), backup: false)
        await store.flush()

        #expect(!store.isFileUnreadable)
        #expect(store.lastError == nil)
        #expect(try file.load() == AppSettings())
        #expect(store.backups.brokenCopies().count == 1)
    }

    @Test func savingResumesOnceTheFileReadsAgain() async throws {
        let file = try brokenFile()
        let store = SettingsStore(file: file)

        try writeInPlace(encoded { $0.numberStyle = .precise }, to: file.url)
        try await waitUntil { !store.isFileUnreadable }
        store.update { $0.keepsDiagnosticLog = true }
        await store.flush()

        #expect(try file.load()?.numberStyle == .precise)
        #expect(try file.load()?.keepsDiagnosticLog == true)
    }

    @Test func removingABrokenFileSavesWhatWaited() async throws {
        let file = try brokenFile()
        let store = SettingsStore(file: file)
        store.update { $0.keepsDiagnosticLog = true }
        await store.flush()

        try FileManager.default.removeItem(at: file.url)
        try await waitUntil { FileManager.default.fileExists(atPath: file.url.path) }
        await store.flush()

        #expect(!store.isFileUnreadable)
        #expect(try file.load()?.keepsDiagnosticLog == true)
    }
}
