import AppKit
import GlassWorkCore

/// A second copy of the app hands over to the one already running and quits, so an install or a relaunch can
/// never leave two of them side by side. A relaunch waits for the old process to end first, so it passes.
private func handOverToRunningCopy() -> Bool {
    guard let bundleID = Bundle.main.bundleIdentifier else { return false }
    let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
    let candidates = running.map {
        SingleInstance.Candidate(processID: $0.processIdentifier, isTerminated: $0.isTerminated)
    }
    guard let other = SingleInstance.other(currentPID: ProcessInfo.processInfo.processIdentifier, among: candidates),
          let app = running.first(where: { $0.processIdentifier == other })
    else { return false }
    app.activate(options: [.activateAllWindows])
    return true
}

// The same executable doubles as the Dock watchdog. That mode is decided before anything of the app exists:
// no application object, no windows, no menus, no collectors.
if let parentPID = DockWatchdog.parentPID(from: CommandLine.arguments) {
    DockWatchdogProcess.run(parentPID: parentPID)
} else if handOverToRunningCopy() {
    exit(0)
} else {
    GlassWorkApp.main()
}
