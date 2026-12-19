import Foundation

/// Serializes encoding, merging unknown keys, atomic writes and watcher reads off the UI executor.
actor SettingsPersistence {
    private let file: SettingsFile
    private var written: Data?

    init(file: SettingsFile) { self.file = file }

    func save(_ settings: AppSettings) throws {
        try Task.checkCancellation()
        written = try file.save(settings)
    }

    func loadExternal() throws -> AppSettings? {
        guard FileManager.default.fileExists(atPath: file.url.path) else { return nil }
        let data = try Data(contentsOf: file.url)
        guard data != written else { return nil }
        var loaded = try JSONDecoder().decode(AppSettings.self, from: data)
        loaded.dock.normalize()
        return loaded
    }
}
