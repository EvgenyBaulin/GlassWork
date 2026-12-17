import Foundation
import GlassWorkCore

/// The body of the `--dock-watchdog` mode: waits for the app to exit and gives the system Dock back if the app
/// left it hidden. Never returns; it exits by itself on every path.
enum DockWatchdogProcess {
    static func run(parentPID: Int32) -> Never {
        // The app stops us with SIGTERM after a clean restore; the default action ends the process.
        let source = DispatchSource.makeProcessSource(identifier: parentPID, eventMask: .exit, queue: .main)
        source.setEventHandler { finish() }
        source.resume()
        // The parent may have died before the source was registered.
        if kill(parentPID, 0) != 0, errno == ESRCH {
            finish()
        }
        dispatchMain()
    }

    private static func finish() -> Never {
        switch DockWatchdog.decide(parentIsGone: true, hasSavedSettings: SystemDock.hasSavedSettings) {
        case .restoreAndLeaveNote:
            // The same restore the app itself uses.
            SystemDock.restore()
            SystemDock.writeWatchdogNote()
        case .exitQuietly, .keepWaiting:
            break
        }
        exit(0)
    }
}
