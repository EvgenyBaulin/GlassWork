import Foundation
@testable import GlassWorkCore
import Testing

/// Hiding became a beta feature: off for everyone once, then whatever the user chooses.
@MainActor
struct HidingBetaTests {
    private func file() throws -> SettingsFile {
        let folder = FileManager.default.temporaryDirectory.appending(path: "GlassWorkBeta-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return SettingsFile(url: folder.appending(path: "settings.json"))
    }

    private func remove(_ file: SettingsFile) {
        try? FileManager.default.removeItem(at: file.url.deletingLastPathComponent())
    }

    @Test func aNewInstallStartsWithHidingOff() throws {
        let file = try file()
        defer { remove(file) }
        let store = SettingsStore(file: file)
        #expect(!store.settings.hiding.isEnabled)
    }

    @Test(arguments: [#""version": 1, "#, ""])
    func olderSettingsWithHidingOnAreTurnedOff(version: String) throws {
        let file = try file()
        defer { remove(file) }
        let json = "{\(version)\"futureKey\": 1, "
            + #""hiding": {"isEnabled": true, "autoHideSeconds": 30, "futureNested": true}}"#
        try Data(json.utf8).write(to: file.url)

        let settings = try #require(try file.load())
        #expect(!settings.hiding.isEnabled)
        #expect(settings.hiding.autoHideSeconds == 30)

        try file.save(settings)
        let saved = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file.url)) as? [String: Any])
        #expect(saved["version"] as? Int == 2)
        #expect(saved["futureKey"] as? Int == 1)
        let hiding = try #require(saved["hiding"] as? [String: Any])
        #expect(hiding["futureNested"] as? Bool == true)
    }

    @Test func turningHidingOnAgainSurvivesARestart() async throws {
        let file = try file()
        defer { remove(file) }
        try Data(#"{"version": 1, "hiding": {"isEnabled": true}}"#.utf8).write(to: file.url)
        let store = SettingsStore(file: file)
        #expect(!store.settings.hiding.isEnabled)

        store.saveDelay = .zero
        store.update { $0.hiding.isEnabled = true }
        await store.flush()

        #expect(SettingsStore(file: file).settings.hiding.isEnabled)
    }
}
