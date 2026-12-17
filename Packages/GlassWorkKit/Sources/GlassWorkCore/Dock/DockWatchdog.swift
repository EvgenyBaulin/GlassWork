import Foundation

/// The decisions of the small helper process that gives the system Dock back when GlassWork dies abnormally.
///
/// The helper is the app's own executable started as `GlassWork --dock-watchdog <parent pid>`. It waits for the
/// parent to exit and then looks at the saved system Dock settings: they are removed by every clean path
/// (quit, SIGTERM, `atexit`), so settings that are still there mean the exit was not clean.
public enum DockWatchdog: Sendable, Equatable {
    /// The parent is still running. Keep waiting.
    case keepWaiting
    /// The parent is gone and the system Dock is still hidden: restore it and leave a note for the next launch.
    case restoreAndLeaveNote
    /// The parent is gone and the system Dock is already back. Nothing to do.
    case exitQuietly

    /// The command-line flag that turns the executable into the helper.
    public static let flag = "--dock-watchdog"

    public static func decide(parentIsGone: Bool, hasSavedSettings: Bool) -> DockWatchdog {
        guard parentIsGone else { return .keepWaiting }
        return hasSavedSettings ? .restoreAndLeaveNote : .exitQuietly
    }

    /// The parent's process id when the arguments ask for the helper, otherwise nil (a normal launch).
    public static func parentPID(from arguments: [String]) -> Int32? {
        guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1),
              let pid = Int32(arguments[index + 1]), pid > 1
        else { return nil }
        return pid
    }

    /// The arguments that start the helper for the given parent.
    public static func arguments(parentPID: Int32) -> [String] {
        [flag, String(parentPID)]
    }
}
