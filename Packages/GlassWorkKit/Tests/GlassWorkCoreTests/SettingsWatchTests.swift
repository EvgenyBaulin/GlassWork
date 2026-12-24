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
        let persistence = SettingsPersistence(file: file)
        #expect(try await persistence.loadExternal() == nil)

        try writeInPlace(encoded { $0.numberStyle = .precise }, to: file.url)
        #expect(try await persistence.loadExternal()?.numberStyle == .precise)
        #expect(try await persistence.loadExternal()?.numberStyle == .precise)
        await persistence.accept()
        #expect(try await persistence.loadExternal() == nil)
    }
}
