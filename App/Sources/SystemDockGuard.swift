import AppKit
import GlassWorkCore
import GlassWorkUI

/// Gives the system Dock back when GlassWork ends in a way the normal quit path does not cover.
///
/// Covered: a normal quit (`prepareToQuit`), `exit()` through `atexit`, and SIGTERM (a logout, `kill`). Not
/// covered by this code: a crash or SIGKILL. No code of the app runs then, so a watchdog process (see
/// `DockWatchdogProcess`) restores the Dock right after. If even that fails, `recoverAtLaunch()` puts it back at
/// the next launch.
@MainActor
enum SystemDockGuard {
    private static var termination: DispatchSourceSignal?
    private static var isInstalled = false

    /// Safe to call again. Called when the Dock takes the system Dock over.
    static func install() {
        guard !isInstalled else { return }
        isInstalled = true
        // `restore()` does nothing once the settings are back, so running it twice is harmless.
        atexit { _ = SystemDock.restore() }
        // A raw handler cannot call CFPreferences or start a process. A dispatch source runs on the main queue.
        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler {
            SystemDock.restore()
            NSApplication.shared.terminate(nil)
        }
        source.resume()
        termination = source
    }

    private static var watchdog: Process?

    private static var watchdogRestarts = 0
    /// Why the system Dock is not as it should be: still on screen next to GlassWork's, or not given back.
    private(set) static var failure: DockTakeoverResult?

    /// Gives the system Dock back, trying twice. The watchdog is let go only once that worked: after a failure it
    /// stays and tries again when this process ends.
    @discardableResult
    static func restore() -> Bool {
        noteRestore(SystemDock.restoreRetrying())
    }

    /// As `restore()`, and also brings back a Dock left hidden with nothing saved.
    @discardableResult
    static func forceRestore() -> Bool {
        noteRestore(SystemDock.forceRestore())
    }

    private static func noteRestore(_ restored: Bool) -> Bool {
        if restored {
            stopWatchdog()
            failure = nil
        } else {
            failure = .notRestored
        }
        return restored
    }

    /// Hides the system Dock, once a watchdog is there to give it back.
    static func takeOver() {
        let result = SystemDock.hide(watchdogRunning: startWatchdog())
        failure = result == .hidden ? nil : result
        if result != .hidden {
            stopWatchdog()
        }
    }

    /// Starts the helper that restores the system Dock if this process dies without cleaning up. At most one.
    /// False when it could not be started.
    private static func startWatchdog() -> Bool {
        guard watchdog?.isRunning != true else { return true }
        guard let executable = Bundle.main.executableURL else { return false }
        // Not `ProcessRunner`: that runs a command to completion with a timeout, and this child has to outlive
        // the app's own death, so it is a plain long-lived `Process` with its output discarded.
        let process = Process()
        process.executableURL = executable
        process.arguments = DockWatchdog.arguments(parentPID: getpid())
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { ended in
            let pid = ended.processIdentifier
            Task { @MainActor in watchdogEnded(pid) }
        }
        do {
            try process.run()
            watchdog = process
            return true
        } catch {
            watchdog = nil
            return false
        }
    }

    /// The watchdog died while the system Dock is hidden. It is started again a couple of times; if that fails,
    /// the system Dock comes back rather than stay hidden with nobody to restore it.
    private static func watchdogEnded(_ pid: Int32) {
        // `stopWatchdog` forgets the process first, so one stopped on purpose ends up here unnoticed.
        guard watchdog?.processIdentifier == pid else { return }
        watchdog = nil
        guard SystemDock.hasMarker else { return }
        watchdogRestarts += 1
        if watchdogRestarts > 2 || !startWatchdog(), restore() { failure = .noWatchdog }
    }

    /// The system Dock is back through a clean path: the helper has nothing left to watch.
    private static func stopWatchdog() {
        if watchdog?.isRunning == true {
            watchdog?.terminate()
        }
        watchdog = nil
    }

    /// Runs once at launch, before the Dock is applied. Says so on screen when the system Dock was put back.
    static func recoverAtLaunch(dockIsOn: Bool) {
        let decision = DockRecovery.decide(
            markerExists: SystemDock.hasMarker,
            hasSavedSettings: SystemDock.hasSavedSettings,
            takesOverAgain: dockIsOn,
            restoredByWatchdog: SystemDock.hasWatchdogNote
        )
        SystemDock.clearWatchdogNote()
        switch decision {
        case .nothing:
            break
        case .clearMarker:
            SystemDock.clearMarker()
        case .restore:
            // A failure shows in the Dock settings; claiming a restore would be wrong.
            if restore() { showRestoredToast() }
        case .announce:
            showRestoredToast()
        }
    }

    private static func showRestoredToast() {
        AppToast.show(loc("The system Dock was restored after an unexpected quit"))
    }
}
