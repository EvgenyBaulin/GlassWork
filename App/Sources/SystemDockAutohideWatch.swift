import Foundation

private extension UserDefaults {
    /// The system Dock's auto-hide, for key-value observing. The name is the key in its preferences.
    @objc dynamic var autohide: Bool {
        bool(forKey: "autohide")
    }
}

/// While GlassWork's Dock stands in, the system Dock stays hidden by auto-hide. ⌥⌘D (or a hand edit) turns that
/// off, which would bring up a second Dock; this puts it back as soon as the preference changes. No polling.
@MainActor
final class SystemDockAutohideWatch {
    private var observation: NSKeyValueObservation?

    init() {
        guard let dock = UserDefaults(suiteName: "com.apple.dock") else { return }
        observation = dock.observe(\.autohide, options: [.new]) { _, change in
            guard change.newValue == false else { return }
            Task { @MainActor in SystemDock.keepHidden() }
        }
    }
}
