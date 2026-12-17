@testable import GlassWorkCore
import Testing

struct DockRecoveryTests {
    @Test func savedSettingsAtLaunchMeanTheLastRunDidNotGiveTheDockBack() {
        #expect(DockRecovery.decide(markerExists: true, hasSavedSettings: true) == .restore)
    }

    /// A run from before the marker existed that crashed.
    @Test func savedSettingsWithoutAMarkerAreRestoredToo() {
        #expect(DockRecovery.decide(markerExists: false, hasSavedSettings: true) == .restore)
    }

    /// Nothing to put back, so no restore and no toast: only the stale marker goes.
    @Test func aMarkerWithNothingSavedIsOnlyCleared() {
        #expect(DockRecovery.decide(markerExists: true, hasSavedSettings: false) == .clearMarker)
    }

    @Test func aCleanLaunchDoesNothing() {
        #expect(DockRecovery.decide(markerExists: false, hasSavedSettings: false) == .nothing)
    }

    /// GlassWork Dock takes over again at once, so the hidden system Dock stays as it is and nothing is shown.
    @Test func aDockThatIsOnKeepsTheSystemDockHidden() {
        #expect(DockRecovery.decide(markerExists: true, hasSavedSettings: true, takesOverAgain: true) == .nothing)
        #expect(DockRecovery.decide(markerExists: true, hasSavedSettings: false, takesOverAgain: true) == .clearMarker)
    }
}

struct DockWatchdogDecisionTests {
    @Test func aRunningParentKeepsTheWatchdogWaiting() {
        #expect(DockWatchdog.decide(parentIsGone: false, hasSavedSettings: true) == .keepWaiting)
        #expect(DockWatchdog.decide(parentIsGone: false, hasSavedSettings: false) == .keepWaiting)
    }

    @Test func aParentThatLeftTheDockHiddenGetsItRestored() {
        #expect(DockWatchdog.decide(parentIsGone: true, hasSavedSettings: true) == .restoreAndLeaveNote)
    }

    @Test func aCleanQuitLeavesNothingToDo() {
        #expect(DockWatchdog.decide(parentIsGone: true, hasSavedSettings: false) == .exitQuietly)
    }

    @Test func theParentPIDComesFromTheFlag() {
        #expect(DockWatchdog.parentPID(from: ["GlassWork", "--dock-watchdog", "4242"]) == 4242)
        #expect(DockWatchdog.parentPID(from: DockWatchdog.arguments(parentPID: 77)) == 77)
    }

    @Test func aNormalLaunchOrABadValueIsNotWatchdogMode() {
        #expect(DockWatchdog.parentPID(from: ["GlassWork"]) == nil)
        #expect(DockWatchdog.parentPID(from: ["GlassWork", "--dock-watchdog"]) == nil)
        #expect(DockWatchdog.parentPID(from: ["GlassWork", "--dock-watchdog", "abc"]) == nil)
        #expect(DockWatchdog.parentPID(from: ["GlassWork", "--dock-watchdog", "1"]) == nil)
    }

    @Test func aNoteFromTheWatchdogIsAnnouncedOnceTheDockIsBack() {
        #expect(DockRecovery.decide(markerExists: false, hasSavedSettings: false, restoredByWatchdog: true)
            == .announce)
    }

    @Test func aMissingNoteChangesNothing() {
        #expect(DockRecovery.decide(markerExists: false, hasSavedSettings: false, restoredByWatchdog: false)
            == .nothing)
    }

    /// The watchdog did not get to restore: the launch restores and says so itself.
    @Test func savedSettingsStillWinOverTheNote() {
        #expect(DockRecovery.decide(markerExists: true, hasSavedSettings: true, restoredByWatchdog: true) == .restore)
    }
}
