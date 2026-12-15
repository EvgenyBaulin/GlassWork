import AppKit
import GlassWorkCore

@MainActor
enum DockFinder {
    static func open() {
        let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first
        let preferences = "com.apple.finder" as CFString
        _ = CFPreferencesAppSynchronize(preferences)
        let action = DockFinderClick.resolve(
            hasWindows: finder.map { DockAppWindows.hasWindows(pid: $0.processIdentifier) } ?? false,
            newWindowTarget: CFPreferencesCopyAppValue("NewWindowTarget" as CFString, preferences) as? String,
            newWindowTargetPath: CFPreferencesCopyAppValue("NewWindowTargetPath" as CFString, preferences) as? String
        )
        finder?.activate()
        let url = URL(filePath: DockApp.finder.path)
        switch action {
        case .activate:
            break
        case let .openFolder(folder):
            // Address Finder explicitly even if another app is the default folder handler.
            NSWorkspace.shared.open(
                [folder], withApplicationAt: url, configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil
            )
        case .reopen:
            // The existing application-open path lets Finder apply its own default or special destination.
            NSWorkspace.shared.openApplication(
                at: url, configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil
            )
        }
    }
}
