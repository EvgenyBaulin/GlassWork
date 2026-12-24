import Foundation
import GlassWorkCore

/// Saves the system Dock's auto-hide settings, hides it, and puts everything back.
enum SystemDock {
    private static let savedKey = "SystemDockSavedSettings"
    private static let keys = ["autohide", "autohide-delay"]
    private static var dock: CFString {
        "com.apple.dock" as CFString
    }

    /// What was saved when GlassWork Dock took over. A value the owner never set is nil.
    struct Saved: Equatable {
        var autoHides: Bool?
        var autoHideDelay: Double?
    }

    /// Nil while the system Dock is untouched. Only reads GlassWork's own copy, never the system's settings.
    static var saved: Saved? {
        guard let values = UserDefaults.standard.dictionary(forKey: savedKey) else { return nil }
        return Saved(autoHides: values["autohide"] as? Bool, autoHideDelay: values["autohide-delay"] as? Double)
    }

    /// The saved delay may be absent: that means the macOS default, never the takeover value of 1000.
    static var revealTiming: DockRevealTiming {
        let delay: Double? = if let saved {
            saved.autoHideDelay
        } else {
            CFPreferencesCopyAppValue("autohide-delay" as CFString, dock) as? Double
        }
        // Takeover never changes the animation preference.
        let modifier = CFPreferencesCopyAppValue("autohide-time-modifier" as CFString, dock) as? Double
        return DockRevealTiming(originalDelay: delay, timeModifier: modifier)
    }

    /// Exists from the moment GlassWork takes the system Dock over until it has given it back.
    static var markerURL: URL {
        URL.applicationSupportDirectory.appending(path: "GlassWork/dock-takeover.marker", directoryHint: .notDirectory)
    }

    static var hasMarker: Bool {
        FileManager.default.fileExists(atPath: markerURL.path(percentEncoded: false))
    }

    /// Left by the watchdog process after it restored the system Dock, so the next launch can say so once.
    static var watchdogNoteURL: URL {
        URL.applicationSupportDirectory.appending(path: "GlassWork/dock-watchdog.note", directoryHint: .notDirectory)
    }

    static var hasWatchdogNote: Bool {
        FileManager.default.fileExists(atPath: watchdogNoteURL.path(percentEncoded: false))
    }

    static func writeWatchdogNote() {
        FileManager.default.createFile(atPath: watchdogNoteURL.path(percentEncoded: false), contents: Data())
    }

    static func clearWatchdogNote() {
        try? FileManager.default.removeItem(at: watchdogNoteURL)
    }

    static var hasSavedSettings: Bool {
        saved != nil
    }

    /// The process that holds the system Dock hidden now, as written in the marker. Nil when nobody says so.
    static var takeoverOwner: Int32? {
        guard let data = FileManager.default.contents(atPath: markerURL.path(percentEncoded: false)) else { return nil }
        return Int32(String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// Writes this process into the marker: a watchdog left by an earlier run must not undo this run's takeover.
    static func claimTakeover() {
        try? FileManager.default.createDirectory(
            at: markerURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        FileManager.default.createFile(
            atPath: markerURL.path(percentEncoded: false),
            contents: Data(String(getpid()).utf8)
        )
    }

    /// Other processes of the app (the watchdog) read the saved settings, so they go to disk right away.
    static func synchronizeSaved() {
        CFPreferencesAppSynchronize(kCFPreferencesCurrentApplication)
    }

    static func clearMarker() {
        try? FileManager.default.removeItem(at: markerURL)
    }

    static func hide() {
        claimTakeover()
        guard UserDefaults.standard.dictionary(forKey: savedKey) == nil else { return }
        // A key the owner never set stays out of the saved values, so restoring removes it again.
        var saved: [String: Any] = [:]
        for key in keys {
            saved[key] = CFPreferencesCopyAppValue(key as CFString, dock)
        }
        UserDefaults.standard.set(saved, forKey: savedKey)
        synchronizeSaved()
        write("autohide", true as CFBoolean)
        write("autohide-delay", 1000.0 as CFNumber)
        relaunch()
    }

    /// Hides the system Dock again if its auto-hide was turned off while GlassWork's Dock has taken over.
    static func keepHidden() {
        guard hasMarker, saved != nil else { return }
        CFPreferencesAppSynchronize(dock)
        guard CFPreferencesCopyAppValue("autohide" as CFString, dock) as? Bool != true else { return }
        write("autohide", true as CFBoolean)
        write("autohide-delay", 1000.0 as CFNumber)
        relaunch()
    }

    static func restore() {
        clearMarker()
        guard let saved = UserDefaults.standard.dictionary(forKey: savedKey) else { return }
        for key in keys {
            write(key, saved[key] as CFPropertyList?)
        }
        UserDefaults.standard.removeObject(forKey: savedKey)
        synchronizeSaved()
        relaunch()
    }

    private static func write(_ key: String, _ value: CFPropertyList?) {
        CFPreferencesSetAppValue(key as CFString, value, dock)
        CFPreferencesAppSynchronize(dock)
    }

    /// The Dock reads these settings only at launch.
    ///
    /// Restarted through launchd: a Dock that quits cleanly counts as a successful exit and stays down.
    private static func relaunch() {
        let launchctl = Process()
        launchctl.executableURL = URL(filePath: "/bin/launchctl")
        launchctl.arguments = ["kickstart", "-k", "gui/\(getuid())/com.apple.Dock.agent"]
        try? launchctl.run()
    }
}
