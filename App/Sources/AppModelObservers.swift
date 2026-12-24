import AppKit
import GlassWorkCore

/// What the Mac tells the app: which app is in front, and when the screen, the session or the Mac goes away.
extension AppModel {
    /// Screen time counts only after the user turns it on.
    func observeFrontApp() {
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let name = app?.localizedName
            let bundle = app?.bundleURL
            MainActor.assumeIsolated {
                guard let self, self.store.settings.widgets.tracksScreenTime else { return }
                self.monitor.activity.appBecameActive(name, category: Self.category(of: bundle))
            }
        }
        observeLock()
    }

    /// An app run from Downloads or Documents stays uncategorized: opening its bundle would ask for permission.
    private static func category(of bundle: URL?) -> AppCategory {
        guard let bundle, !ProtectedFolders.contains(bundle.path(percentEncoded: false), home: NSHomeDirectory())
        else { return .other }
        let declared = Bundle(url: bundle)?.object(forInfoDictionaryKey: "LSApplicationCategoryType") as? String
        return AppCategory(appStoreCategory: declared)
    }

    /// Locking keeps the display on for a while, so sleep alone would miss most breaks.
    private func observeLock() {
        let center = DistributedNotificationCenter.default()
        let locked = Notification.Name("com.apple.screenIsLocked")
        let unlocked = Notification.Name("com.apple.screenIsUnlocked")
        center.addObserver(forName: locked, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.setPause(.locked, true) }
        }
        center.addObserver(forName: unlocked, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.setPause(.locked, false) }
        }
    }

    private func screenAway(_ isAway: Bool) {
        guard store.settings.widgets.tracksScreenTime else { return }
        if isAway {
            monitor.activity.screenWentAway()
        } else {
            monitor.activity.screenCameBack()
        }
    }

    /// Nothing is read while the Mac sleeps, the screen is off or locked, or another user is active.
    func observeSleep() {
        monitor.sleeps.load()
        let center = NSWorkspace.shared.notificationCenter
        let causes: [(name: Notification.Name, change: PauseChange)] = [
            (NSWorkspace.willSleepNotification, PauseChange(.sleeping, true)),
            (NSWorkspace.didWakeNotification, PauseChange(.sleeping, false)),
            (NSWorkspace.screensDidSleepNotification, PauseChange(.displayAsleep, true)),
            (NSWorkspace.screensDidWakeNotification, PauseChange(.displayAsleep, false)),
            (NSWorkspace.sessionDidResignActiveNotification, PauseChange(.sessionInactive, true)),
            (NSWorkspace.sessionDidBecomeActiveNotification, PauseChange(.sessionInactive, false)),
        ]
        // The fan loop keeps running through a locked screen, so only real sleep ends it.
        center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.monitor.sleeps.record(.sleep)
                Task { await self.fans.willSleep() }
                Task { await self.charging.willSleep() }
            }
        }
        center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.monitor.sleeps.record(.wake)
                self?.fans.didWake()
                self?.charging.didWake()
            }
        }
        for (name, change) in causes {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.setPause(change.reason, change.isActive) }
            }
        }
    }

    /// Adds or removes one cause. Work stops when the first appears and starts again when the last is gone.
    func setPause(_ reason: PauseReasons, _ isActive: Bool) {
        let before = pauseReasons
        if isActive {
            pauseReasons.insert(reason)
        } else {
            pauseReasons.remove(reason)
        }
        guard pauseReasons.isPaused != before.isPaused else { return }
        dock.pauseChanged()
        if pauseReasons.isPaused {
            monitor.stop()
            clipboard.setPaused(true)
            statusBar.setPaused(true)
            dock.state.isPaused = true
            islandFeeds.setPaused(true)
            buildWatcher.setPaused(true)
            screenAway(true)
        } else {
            // A pause the user chose outlasts a wake; it ends on its own clock.
            updatePause.resumeIfDue()
            if !updatePause.isPaused {
                monitor.start()
            }
            clipboard.setPaused(false)
            statusBar.setPaused(false)
            dock.state.isPaused = false
            islandFeeds.setPaused(false)
            buildWatcher.setPaused(false)
            screenAway(false)
            writeHeartbeat()
        }
    }
}

/// One cause of a pause coming or going.
private struct PauseChange {
    let reason: PauseReasons
    let isActive: Bool

    init(_ reason: PauseReasons, _ isActive: Bool) {
        self.reason = reason
        self.isActive = isActive
    }
}
