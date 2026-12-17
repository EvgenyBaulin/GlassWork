import Foundation
import GlassWorkCore

/// The body of the `--dock-watchdog` mode: waits for the app to exit and gives the system Dock back if the app
/// left it hidden. Never returns; it exits by itself on every path.
enum DockWatchdogProcess {
    static func run(parentPID: Int32) -> Never {
        // The app stops us with SIGTERM after a clean restore. It ignores that signal itself and a child
        // inherits that, so the default action (ending the process) is put back first.
        signal(SIGTERM, SIG_DFL)
        let source = DispatchSource.makeProcessSource(identifier: parentPID, eventMask: .exit, queue: .main)
        source.setEventHandler { finish(parentPID: parentPID) }
        source.resume()
        // The parent may have died before the source was registered.
        if kill(parentPID, 0) != 0, errno == ESRCH {
            finish(parentPID: parentPID)
        }
        dispatchMain()
    }

    private static func finish(parentPID: Int32) -> Never {
        SystemDock.synchronizeSaved()
        let decision = DockWatchdog.decide(
            parentIsGone: true,
            hasSavedSettings: SystemDock.hasSavedSettings,
            parentPID: parentPID,
            takeoverOwner: SystemDock.takeoverOwner
        )
        switch decision {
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
