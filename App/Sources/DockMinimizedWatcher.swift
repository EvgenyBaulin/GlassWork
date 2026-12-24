import AppKit
import GlassWorkCore

/// Keeps the Dock's minimised windows up to date from Accessibility and workspace notifications. No polling.
///
/// GlassWork's own windows are read from AppKit: asking Accessibility about one's own process from another thread
/// would run AppKit there.
@MainActor
final class DockMinimizedWatcher {
    private let state: DockLiveState
    private let changed: () -> Void
    private let observer = DockWindowObserver()
    private var list = DockMinimizedList()
    private var scans: [Int32: Task<Void, Never>] = [:]
    /// Scans in a row that the app did not answer.
    private var timeouts: [Int32: Int] = [:]
    private var tokens: [(NotificationCenter, NSObjectProtocol)] = []
    private var wasTrusted = false
    private let own = getpid()

    init(state: DockLiveState, changed: @escaping () -> Void) {
        self.state = state
        self.changed = changed
    }

    func start() {
        guard tokens.isEmpty else { return }
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.didDeactivateApplicationNotification,
            NSWorkspace.didHideApplicationNotification,
            NSWorkspace.didUnhideApplicationNotification,
        ] {
            listen(workspace, name, pid: Self.applicationPID) { $0.appChanged($1) }
        }
        listen(workspace, NSWorkspace.didTerminateApplicationNotification, pid: Self.applicationPID) { $0.quit($1) }
        let center = NotificationCenter.default
        listen(center, .dockWindowsChanged, pid: { $0.userInfo?["pid"] as? Int32 }) { $0.schedule($1) }
        let own = own
        for name in [
            NSWindow.didMiniaturizeNotification,
            NSWindow.didDeminiaturizeNotification,
            NSWindow.willCloseNotification,
        ] {
            listen(center, name, pid: { _ in own }) { $0.schedule($1) }
        }
        refreshAll()
    }

    func stop() {
        for (center, token) in tokens {
            center.removeObserver(token)
        }
        tokens = []
        scans.values.forEach { $0.cancel() }
        scans = [:]
        timeouts = [:]
        list.removeAll()
        state.minimized = []
        state.minimizedPictures = [:]
        let observer = observer
        Task { await observer.detachAll() }
    }

    /// The app comes forward and the window comes back out.
    func restore(_ window: DockMinimizedWindow) {
        if window.pid == own {
            ownWindow(window.id)?.deminiaturize(nil)
            NSApp.activate()
            return
        }
        let observer = observer
        Task {
            await observer.restore(pid: window.pid, id: window.id)
            NSRunningApplication(processIdentifier: window.pid)?.activate()
            schedule(window.pid)
        }
    }

    func close(_ window: DockMinimizedWindow) {
        if window.pid == own {
            ownWindow(window.id)?.close()
            schedule(own)
            return
        }
        let observer = observer
        Task {
            if await observer.close(pid: window.pid, id: window.id) {
                restore(window)
            }
            schedule(window.pid)
        }
    }

    private nonisolated static func applicationPID(_ note: Notification) -> Int32? {
        (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier
    }

    private func listen(
        _ center: NotificationCenter,
        _ name: Notification.Name,
        pid: @escaping @Sendable (Notification) -> Int32?,
        _ handle: @escaping @MainActor @Sendable (DockMinimizedWatcher, Int32) -> Void
    ) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
            guard let pid = pid(note) else { return }
            MainActor.assumeIsolated {
                if let self { handle(self, pid) }
            }
        }
        tokens.append((center, token))
    }

    private func appChanged(_ pid: Int32) {
        // A grant given while the Dock is up takes effect at the next switch of apps.
        if Accessibility.isTrusted != wasTrusted {
            refreshAll()
        } else {
            schedule(pid)
        }
    }

    private func refreshAll() {
        wasTrusted = Accessibility.isTrusted
        if !wasTrusted {
            list.removeAll()
            publish()
        }
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            schedule(app.processIdentifier)
        }
        schedule(own)
    }

    private func quit(_ pid: Int32) {
        scans.removeValue(forKey: pid)?.cancel()
        timeouts[pid] = nil
        list.remove(pid: pid)
        let observer = observer
        Task { await observer.detach(pid: pid) }
        publish()
    }

    /// Notifications come in bursts: one read once they settle.
    private func schedule(_ pid: Int32) {
        timeouts[pid] = nil
        scan(pid, after: .milliseconds(150))
    }

    private func scan(_ pid: Int32, after delay: Duration) {
        scans[pid]?.cancel()
        scans[pid] = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await self?.scan(pid)
        }
    }

    private func scan(_ pid: Int32) async {
        // `dockApp` leaves GlassWork out, but its own windows belong in the Dock like any other.
        if pid == own {
            list.update(pid: pid, windows: ownWindows(Self.ownApp))
            publish()
            return
        }
        guard let running = NSRunningApplication(processIdentifier: pid), !running.isTerminated,
              let app = running.dockApp, Accessibility.isTrusted
        else { return }
        let found = await observer.scan(pid: pid, app: app)
        guard !Task.isCancelled else { return }
        guard let found else {
            // What was known stays. A busy app is asked again a few times, then at its next notification.
            let failures = timeouts[pid, default: 0] + 1
            timeouts[pid] = failures
            if let delay = DockScanRetry.delay(afterTimeouts: failures) {
                scan(pid, after: delay)
            }
            return
        }
        timeouts[pid] = nil
        list.update(pid: pid, windows: found)
        publish()
    }

    private static var ownApp: DockApp {
        let url = Bundle.main.bundleURL
        return DockApp(
            path: url.path(percentEncoded: false),
            name: NSRunningApplication.current.localizedName ?? url.deletingPathExtension().lastPathComponent
        )
    }

    private func ownWindows(_ app: DockApp) -> [DockMinimizedWindow] {
        let height = NSScreen.screens.first?.frame.height ?? 0
        return NSApp.windows.filter(\.isMiniaturized).map { window in
            DockMinimizedWindow(
                // Negative, so it never meets a number handed out for another app's window.
                id: -window.windowNumber,
                pid: own,
                app: app,
                title: window.title.isEmpty ? nil : window.title,
                frame: ScreenSpace.flipped(window.frame, primaryHeight: height)
            )
        }
    }

    private func ownWindow(_ id: Int) -> NSWindow? {
        NSApp.windows.first { -$0.windowNumber == id }
    }

    private func publish() {
        let intoApp = DockSystemOptions.current.minimizesIntoApp
        guard state.minimized != list.windows || state.minimizesIntoApp != intoApp else { return }
        let new = list.windows.filter { window in !state.minimized.contains { $0.id == window.id } }
        state.minimizesIntoApp = intoApp
        state.minimized = list.windows
        let ids = Set(list.windows.map(\.id))
        state.minimizedPictures = state.minimizedPictures.filter { ids.contains($0.key) }
        changed()
        guard !new.isEmpty else { return }
        Task { [weak self] in
            let pictures = await DockWindowPictures.capture(new)
            guard let self else { return }
            for (id, picture) in pictures where state.minimized.contains(where: { $0.id == id }) {
                state.minimizedPictures[id] = picture
            }
        }
    }
}
