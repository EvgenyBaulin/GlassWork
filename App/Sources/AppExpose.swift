import AppKit

/// "Show All Windows" as the system Dock does it: App Exposé for one app.
///
/// macOS has no public call for App Exposé. The Dock answers a notification that `CoreDockSendNotification` sends;
/// the symbol is looked up at run time, so a system without it falls back to bringing every window forward.
enum AppExpose {
    private typealias SendNotification = @convention(c) (CFString, Int32) -> Void

    private static let send: SendNotification? = {
        let everywhere = UnsafeMutableRawPointer(bitPattern: -2)
        return dlsym(everywhere, "CoreDockSendNotification").map { unsafeBitCast($0, to: SendNotification.self) }
    }()

    /// The notification shows App Exposé for the frontmost app, so the app comes forward first.
    @MainActor
    static func show(_ app: NSRunningApplication) {
        app.activate(options: .activateAllWindows)
        guard let send else { return }
        // Activation takes effect a moment later; sent at once, Exposé would open for the app in front before.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            send("com.apple.expose.front.awake" as CFString, 0)
        }
    }
}
