import AppKit
import GlassWorkCore

/// Saves the system Dock's auto-hide settings, hides it, and puts everything back.
enum SystemDock {
    private static let savedKey = "SystemDockSavedSettings"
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

    /// Other processes of the app (the watchdog) read the saved settings, so they go to disk right away.
    static func synchronizeSaved() {
        CFPreferencesAppSynchronize(kCFPreferencesCurrentApplication)
    }

    static func clearMarker() {
        try? FileManager.default.removeItem(at: markerURL)
    }

    private static var takeover: DockTakeover<Preferences> {
        DockTakeover(store: Preferences())
    }

    static func hide(watchdogRunning: Bool) -> DockTakeoverResult {
        takeover.takeOver(pid: getpid(), watchdogRunning: watchdogRunning)
    }

    /// Hides the system Dock again if its auto-hide was turned off while GlassWork's Dock has taken over.
    static func keepHidden() {
        guard hasMarker else { return }
        takeover.keepHidden()
    }

    @discardableResult
    static func restore() -> Bool {
        takeover.restore()
    }

    static func restoreRetrying() -> Bool {
        takeover.restoreRetrying()
    }

    @discardableResult
    static func forceRestore() -> Bool {
        takeover.forceRestore()
    }

    /// The real preferences, marker file and Dock process behind `DockTakeover`.
    private struct Preferences: DockPreferencesStore {
        func read() -> DockHideSettings {
            CFPreferencesAppSynchronize(SystemDock.dock)
            return DockHideSettings(
                autoHides: CFPreferencesCopyAppValue("autohide" as CFString, SystemDock.dock) as? Bool,
                delay: CFPreferencesCopyAppValue("autohide-delay" as CFString, SystemDock.dock) as? Double
            )
        }

        func write(_ settings: DockHideSettings) -> Bool {
            CFPreferencesSetAppValue(
                "autohide" as CFString, settings.autoHides.map { $0 as CFBoolean }, SystemDock.dock
            )
            CFPreferencesSetAppValue(
                "autohide-delay" as CFString, settings.delay.map { $0 as CFNumber }, SystemDock.dock
            )
            return CFPreferencesAppSynchronize(SystemDock.dock)
        }

        var original: DockHideSettings? {
            get {
                SystemDock.saved.map { DockHideSettings(autoHides: $0.autoHides, delay: $0.autoHideDelay) }
            }
            nonmutating set {
                if let newValue {
                    // A key the owner never set stays out of the saved values, so restoring removes it again.
                    var values: [String: Any] = [:]
                    values["autohide"] = newValue.autoHides
                    values["autohide-delay"] = newValue.delay
                    UserDefaults.standard.set(values, forKey: SystemDock.savedKey)
                } else {
                    UserDefaults.standard.removeObject(forKey: SystemDock.savedKey)
                }
                SystemDock.synchronizeSaved()
            }
        }

        func setOwner(_ pid: Int32?) {
            guard let pid else { return SystemDock.clearMarker() }
            try? FileManager.default.createDirectory(
                at: SystemDock.markerURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            FileManager.default.createFile(
                atPath: SystemDock.markerURL.path(percentEncoded: false),
                contents: Data(String(pid).utf8)
            )
        }

        /// The Dock reads these settings only at launch.
        ///
        /// Restarted through launchd: a Dock that quits cleanly counts as a successful exit and stays down. When
        /// launchd refuses, ending the process by force makes it start the Dock again.
        func restart() -> Bool {
            let launchctl = Process()
            launchctl.executableURL = URL(filePath: "/bin/launchctl")
            launchctl.arguments = ["kickstart", "-k", "gui/\(getuid())/com.apple.Dock.agent"]
            // Not `waitUntilExit`, which runs the run loop: this is also called while the app is quitting.
            let done = DispatchSemaphore(value: 0)
            launchctl.terminationHandler = { _ in done.signal() }
            if (try? launchctl.run()) != nil,
               done.wait(timeout: .now() + 3) == .success,
               launchctl.terminationStatus == 0
            {
                return true
            }
            return NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock")
                .first?.forceTerminate() ?? false
        }
    }
}
