import Foundation
import NetGuardCore
import Observation

/// Keeps `GuardSettings` in `netguard.json` next to `settings.json`. A separate file: network protection
/// is not part of presets, backups or the settings undo history. Garbage or a missing file yields defaults.
@MainActor @Observable
public final class NetGuardSettingsStore {
    public private(set) var settings: GuardSettings
    /// True when nothing was stored before this process.
    public let isFirstLaunch: Bool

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
        } else {
            settings = GuardSettings()
            isFirstLaunch = true
        }
    }

    /// Applies the edit, saves when something changed, and returns the new settings.
    @discardableResult
    public func update(_ edit: (inout GuardSettings) -> Void) -> GuardSettings {
        var edited = settings
        edit(&edited)
        guard edited != settings else { return edited }
        settings = edited
        save()
        return edited
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(settings) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }
}
