import Foundation
import GlassWorkCore

// The same executable doubles as the Dock watchdog. That mode is decided before anything of the app exists:
// no application object, no windows, no menus, no collectors.
if let parentPID = DockWatchdog.parentPID(from: CommandLine.arguments) {
    DockWatchdogProcess.run(parentPID: parentPID)
} else {
    GlassWorkApp.main()
}
