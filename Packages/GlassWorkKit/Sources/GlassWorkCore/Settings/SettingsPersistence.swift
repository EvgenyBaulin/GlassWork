import Foundation

/// Serializes encoding, merging unknown keys, atomic writes and watcher reads off the UI executor.
actor SettingsPersistence {
    private let file: SettingsFile
    /// The bytes behind what the store holds: read at launch, saved, or an applied hand edit.
    /// The folder watcher also fires for other files, so an unchanged file must not count as an edit.
    private var known: Data?
    /// What `loadExternal` returned last, not yet applied.
    private var loaded: Data?

    init(file: SettingsFile) {
        self.file = file
        known = try? Data(contentsOf: file.url)
    }

    func save(_ settings: AppSettings) throws {
        try Task.checkCancellation()
        known = try file.save(settings)
    }

    func loadExternal() throws -> AppSettings? {
        guard FileManager.default.fileExists(atPath: file.url.path) else { return nil }
        let data = try Data(contentsOf: file.url)
        guard data != known else { return nil }
        var settings = try JSONDecoder().decode(AppSettings.self, from: data)
        settings.dock.normalize()
        loaded = data
        return settings
    }

    /// The last loaded edit was applied. A read that was dropped stays unknown and is returned again.
    func accept() {
        known = loaded
    }
}
