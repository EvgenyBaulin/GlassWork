import Foundation

/// What to do at launch about a system Dock that a previous run left hidden.
///
/// GlassWork saves the system Dock's settings when its Dock takes over and puts them back on a clean quit, on
/// SIGTERM and from `atexit`. A hard crash (a signal that cannot be caught, a power cut) runs none of those, so the
/// settings are still saved at the next launch. A helper process (`DockWatchdog`) normally restores the Dock right
/// after the crash; this decision covers the case where it could not (it was killed too, or never started) and
/// tells the owner about a restore the helper already did.
public enum DockRecovery: Sendable, Equatable {
    case nothing
    /// The marker is left over but the settings are already back. Remove the marker.
    case clearMarker
    /// Restore the system Dock now, and say so.
    case restore
    /// The helper process already restored the Dock after an unexpected quit. Only say so, once.
    case announce

    /// `takesOverAgain`: GlassWork Dock is on, so the system Dock stays hidden as it is and the saved settings stay
    /// the original ones; restoring first would only restart the system Dock twice.
    public static func decide(
        markerExists: Bool,
        hasSavedSettings: Bool,
        takesOverAgain: Bool = false,
        restoredByWatchdog: Bool = false
    ) -> DockRecovery {
        if takesOverAgain, hasSavedSettings {
            return .nothing
        }
        if hasSavedSettings {
            return .restore
        }
        if restoredByWatchdog {
            return .announce
        }
        return markerExists ? .clearMarker : .nothing
    }
}
