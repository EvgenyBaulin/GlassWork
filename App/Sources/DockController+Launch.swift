import AppKit
import GlassWorkCore

extension DockController {
    /// Bounces from the click until the app is up, and stops at once if it cannot start.
    func launch(_ app: DockApp) {
        if app.isFinder {
            DockFinder.open()
            return
        }
        let url = URL(filePath: app.path)
        guard url.pathExtension == "app" else {
            NSWorkspace.shared.open(url)
            return
        }
        tracker.begin(app.path, isRunning: runningApp(app) != nil, at: Date())
        showLaunches()
        NSWorkspace.shared.openApplication(at: url, configuration: .init()) { [weak self] _, error in
            let failed = error != nil
            Task { @MainActor in self?.launchReturned(app.path, failed: failed) }
        }
    }

    private func launchReturned(_ path: String, failed: Bool) {
        if failed {
            tracker.fail(path)
        }
        refreshRunning()
    }

    /// Running dots follow the process; bouncing stops when it finishes launching or activates.
    func refreshRunning() {
        let apps = state.settings.apps + state.recentApps
        for app in apps where bundleIDs[app.path] == nil {
            bundleIDs[app.path] = Bundle(path: app.path)?.bundleIdentifier
        }
        let systemApps = NSWorkspace.shared.runningApplications
        let running = systemApps.map {
            RunningApp(bundleID: $0.bundleIdentifier, path: $0.bundleURL?.path(percentEncoded: false))
        }
        state.running = DockRunningApps.match(apps, bundleIDs: bundleIDs, running: running)
        let ready = systemApps.filter(\.isFinishedLaunching).map {
            RunningApp(bundleID: $0.bundleIdentifier, path: $0.bundleURL?.path(percentEncoded: false))
        }
        let active = systemApps.filter(\.isActive).map {
            RunningApp(bundleID: $0.bundleIdentifier, path: $0.bundleURL?.path(percentEncoded: false))
        }
        tracker.update(
            running: DockRunningApps.match(apps, bundleIDs: bundleIDs, running: ready),
            activated: DockRunningApps.match(apps, bundleIDs: bundleIDs, running: active), at: Date()
        )
        tiles.refreshHidden()
        showLaunches()
    }

    private func showLaunches() {
        // "Animate opening applications" is a system setting; with it off, nothing bounces.
        let animates = DockSystemOptions.current.animatesLaunches
        let bouncing = animates ? tracker.launching : []
        if state.launching != bouncing {
            state.launching = bouncing
            updateSpace()
        }
        expiry?.cancel()
        guard !model.pauseReasons.isPaused, let deadline = tracker.nextDeadline else { return }
        expiry = Task { [weak self] in
            // Read readiness only while launching; didLaunch can arrive before isFinishedLaunching changes.
            try? await Task.sleep(for: .seconds(max(0, min(0.1, deadline.timeIntervalSinceNow))))
            guard let self, !Task.isCancelled else { return }
            refreshRunning()
        }
    }
}
