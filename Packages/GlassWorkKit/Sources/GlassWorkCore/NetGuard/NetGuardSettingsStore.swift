import Foundation
import NetGuardCore
import Observation

/// Keeps `GuardSettings` in `netguard.json` next to `settings.json`. A separate file: network protection
/// is not part of presets, backups or the settings undo history. A missing file yields defaults; a file
/// that exists but cannot be read keeps protection on and paused (`GuardSettings.unreadable`) until it is
/// fixed or explicitly reset. The file is readable by the user only.
@MainActor @Observable
public final class NetGuardSettingsStore {
    public private(set) var settings: GuardSettings
    /// True when nothing was stored before this process.
    public let isFirstLaunch: Bool
    /// Why the last write failed; nil once one succeeds.
    public private(set) var saveError: String?

    @ObservationIgnored private let url: URL

    public static var defaultURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "GlassWork/netguard.json")
    }

    public init(url: URL = NetGuardSettingsStore.defaultURL) {
        self.url = url
        if let data = try? Data(contentsOf: url) {
            settings = GuardSettings.decode(data)
            isFirstLaunch = false
        } else if FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) {
            settings = .unreadableFile
            isFirstLaunch = false
        } else {
            settings = GuardSettings()
            isFirstLaunch = true
        }
    }

    /// Applies the edit, saves when something changed, and returns the new settings.
    ///
    /// A damaged file refuses edits: what stands in for its protected fields would be saved with the one
    /// change and could open traffic. `replacingDamaged` is the confirmed reset.
    @discardableResult
    public func update(replacingDamaged: Bool = false, _ edit: (inout GuardSettings) -> Void) -> GuardSettings {
        guard replacingDamaged || !settings.unreadable else { return settings }
        var edited = settings
        edit(&edited)
        edited.normalizeAdvanced()
        edited.unreadable = false
        guard edited != settings else { return edited }
        do {
            try save(edited)
            saveError = nil
        } catch {
            saveError = error.localizedDescription
            // A reset counts only once it is on disk: otherwise protection would be off until the next launch
            // reads the damaged file again.
            if settings.unreadable {
                return settings
            }
        }
        settings = edited
        return edited
    }

    private func save(_ settings: GuardSettings) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let encoded = try encoder.encode(settings)
        guard var object = try JSONSerialization.jsonObject(with: encoded) as? [String: Any]
        else { throw CocoaError(.coderInvalidValue) }
        let oldData = try? Data(contentsOf: url)
        let old = oldData.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        if let sources = object["sources"] as? [[String: Any]], let previous = old["sources"] as? [[String: Any]] {
            object["sources"] = sources.map { row in
                let previousRow = previous.first { $0["url"] as? String == row["url"] as? String } ?? [:]
                var merged = SettingsFile.overlay(row, on: previousRow)
                merged["parser"] = Self.mergedParser(row["parser"], on: previousRow["parser"])
                return merged
            }
        }
        let data = try JSONSerialization.data(
            withJSONObject: SettingsFile.overlay(object, on: old), options: [.prettyPrinted, .sortedKeys]
        )
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
        try? FileManager.default.setAttributes(
            [.posixPermissions: 0o600],
            ofItemAtPath: url.path(percentEncoded: false)
        )
    }

    /// `{"<case>": {…}}`. Unknown keys are kept, inside the case and beside it; only another known case is
    /// removed, since two cases in one object would not decode.
    private static func mergedParser(_ new: Any?, on old: Any?) -> Any? {
        guard let new = new as? [String: Any], let old = old as? [String: Any] else { return new }
        let kept = old.filter { new[$0.key] != nil || !IPSource.Parser.storedNames.contains($0.key) }
        return SettingsFile.overlay(new, on: kept)
    }
}
