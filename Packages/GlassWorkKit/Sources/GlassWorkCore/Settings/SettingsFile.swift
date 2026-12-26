import Foundation

/// Reads and writes settings.json, keeping keys this version does not know about.
public struct SettingsFile: Sendable {
    public let url: URL

    public init(url: URL = SettingsFile.defaultURL) {
        self.url = url
    }

    public static var defaultURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "GlassWork/settings.json", directoryHint: .notDirectory)
    }

    public func load() throws -> AppSettings? {
        guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else { return nil }
        return try JSONDecoder().decode(AppSettings.self, from: Data(contentsOf: url))
    }

    /// With `merging` false nothing of the file that is there is kept.
    @discardableResult
    public func save(_ settings: AppSettings, merging: Bool = true) throws -> Data {
        var settings = settings
        settings.dock.normalize()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let encoded = try encoder.encode(settings)
        let object = try JSONSerialization.jsonObject(with: encoded) as? [String: Any] ?? [:]
        let existing = merging ? existingObject() : [:]
        let merged = Self.overlay(object, on: existing)
        guard !merging || !NSDictionary(dictionary: merged).isEqual(to: existing) else {
            return try Data(contentsOf: url)
        }
        let data = try JSONSerialization.data(
            withJSONObject: merged,
            options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        )
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try data.write(to: url, options: .atomic)
        return data
    }

    private func existingObject() -> [String: Any] {
        guard let data = try? Data(contentsOf: url),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return [:] }
        return object
    }

    /// Dictionaries whose entries the model adds and removes. It reads every key, a newer version's included, so
    /// an entry it no longer has was removed. Maps keyed by a kind or an option name are not listed: every known
    /// key is always written there, and the others belong to a newer version.
    static let entryMaps: Set = ["cardOptions", "excludedAliases", "records"]

    /// The entries of `new` alone, each keeping the unknown keys inside its old value.
    static func overlayEntries(_ new: [String: Any], on old: [String: Any]) -> [String: Any] {
        Dictionary(uniqueKeysWithValues: new.map { key, value in
            guard let inner = value as? [String: Any], let existing = old[key] as? [String: Any] else {
                return (key, value)
            }
            return (key, overlay(inner, on: existing))
        })
    }

    /// Recursively applies `new` over `old`; keys only present in `old` survive, except in `entryMaps`.
    static func overlay(_ new: [String: Any], on old: [String: Any]) -> [String: Any] {
        var result = removingCleared(from: old, keeping: new)
        for (key, value) in new {
            if key == "pairDecimals" || (key == "options" && new["id"] is String) {
                result[key] = value
            } else if entryMaps.contains(key), let inner = value as? [String: Any],
                      let existing = old[key] as? [String: Any]
            {
                result[key] = overlayEntries(inner, on: existing)
            } else if let inner = value as? [String: Any], let existing = old[key] as? [String: Any] {
                result[key] = key == "dock"
                    ? SettingsDockOverlay.overlay(inner, on: existing) : overlay(inner, on: existing)
            } else if ["modules", "pairs", "places"].contains(key),
                      let rows = value as? [[String: Any]], let previous = old[key] as? [[String: Any]]
            {
                let merged = rows.map { row in
                    let existing = previous.first { candidate in
                        if let id = row["id"] {
                            return String(describing: candidate["id"] ?? "") == String(describing: id)
                        }
                        return row["base"] as? String == candidate["base"] as? String
                            && row["quote"] as? String == candidate["quote"] as? String
                    } ?? [:]
                    return overlay(row, on: existing)
                }
                result[key] = key == "modules" ? merged + unreadModules(in: previous, besides: rows) : merged
            } else {
                result[key] = value
            }
        }
        return result
    }

    /// Settings whose nil means "none". The encoder leaves a nil out, so the old value must not survive it.
    private static let clearableKeys = [
        "activePreset", "presetID", "calendarIDs", "weatherPlaceID", "barPair", "decimalPlaces",
        "symbol", "emoji", "tint",
    ]

    static func removingCleared(from old: [String: Any], keeping new: [String: Any]) -> [String: Any] {
        var result = old
        for key in clearableKeys where new[key] == nil {
            result[key] = nil
        }
        return result
    }

    /// Modules of a newer version are skipped on reading; saving must not delete them.
    private static func unreadModules(in old: [[String: Any]], besides new: [[String: Any]]) -> [[String: Any]] {
        let written = Set(new.compactMap { $0["id"] as? String })
        return old.filter { row in
            guard let id = row["id"] as? String, !written.contains(id),
                  let data = try? JSONSerialization.data(withJSONObject: row) else { return false }
            return (try? JSONDecoder().decode(ModuleSettings.self, from: data)) == nil
        }
    }
}
