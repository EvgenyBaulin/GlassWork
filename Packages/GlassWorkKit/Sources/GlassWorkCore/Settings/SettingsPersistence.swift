import Foundation

/// settings.json is there but cannot be read, so saving would destroy what is in it.
struct SettingsFileUnreadable: LocalizedError {
    let reason: any Error

    var errorDescription: String? {
        reason.localizedDescription
    }
}

/// Serializes encoding, merging unknown keys, atomic writes and watcher reads off the UI executor.
actor SettingsPersistence {
    private let file: SettingsFile
    private let backups: SettingsBackups
    /// The bytes behind what the store holds: read at launch, saved, or an applied hand edit.
    /// The folder watcher also fires for other files, so an unchanged file must not count as an edit.
    /// Never bytes that do not decode.
    private var known: Data?

    init(file: SettingsFile, backups: SettingsBackups) {
        self.file = file
        self.backups = backups
        let data = try? Data(contentsOf: file.url)
        known = data.flatMap { (try? Self.decode($0)) == nil ? nil : $0 }
        known.map(backups.keepWorking)
    }

    /// Refuses to write over a file that cannot be read, unless the user asked to replace it.
    func save(_ settings: AppSettings, replacingUnreadable: Bool = false) throws {
        try Task.checkCancellation()
        var isUnreadable = false
        if FileManager.default.fileExists(atPath: file.url.path) {
            do {
                let data = try Data(contentsOf: file.url)
                if data != known {
                    do {
                        _ = try Self.decode(data)
                    } catch {
                        backups.keepBroken(data)
                        throw error
                    }
                }
            } catch {
                guard replacingUnreadable else { throw SettingsFileUnreadable(reason: error) }
                isUnreadable = true
            }
        }
        known = try file.save(settings, merging: !isUnreadable)
        known.map(backups.keepWorking)
    }

    /// Returns the settings of a changed file with the bytes they came from, or nil for a missing or unchanged one.
    /// Throws for a file that cannot be read, after keeping a copy of it.
    func loadExternal() throws -> (settings: AppSettings, data: Data)? {
        guard FileManager.default.fileExists(atPath: file.url.path) else { return nil }
        let data = try Data(contentsOf: file.url)
        guard data != known else { return nil }
        do {
            return try (Self.decode(data), data)
        } catch {
            backups.keepBroken(data)
            throw error
        }
    }

    /// These bytes were applied. A read that was dropped stays unknown and is returned again.
    func accept(_ data: Data) {
        known = data
        backups.keepWorking(data)
    }

    private static func decode(_ data: Data) throws -> AppSettings {
        var settings = try JSONDecoder().decode(AppSettings.self, from: data)
        settings.dock.normalize()
        return settings
    }
}
