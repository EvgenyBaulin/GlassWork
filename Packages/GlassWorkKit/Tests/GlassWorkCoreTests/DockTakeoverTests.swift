import CoreGraphics
@testable import GlassWorkCore
import Testing

/// The system Dock's preferences and process, in memory.
private final class FakeDock: DockPreferencesStore {
    var current: DockHideSettings
    var original: DockHideSettings?
    var owner: Int32?
    var restarts = 0
    var refusesRestart = false
    var refusesWrite = false

    init(_ current: DockHideSettings = DockHideSettings(autoHides: false, delay: 0.2)) {
        self.current = current
    }

    func read() -> DockHideSettings {
        current
    }

    func write(_ settings: DockHideSettings) -> Bool {
        if !refusesWrite {
            current = settings
        }
        return !refusesWrite
    }

    func setOwner(_ pid: Int32?) {
        owner = pid
    }

    func restart() -> Bool {
        restarts += 1
        return !refusesRestart
    }
}

struct DockTakeoverTests {
    private let owners = DockHideSettings(autoHides: false, delay: 0.2)

    private func takenOver(_ dock: FakeDock, pid: Int32 = 100) -> DockTakeover<FakeDock> {
        let takeover = DockTakeover(store: dock)
        #expect(takeover.takeOver(pid: pid, watchdogRunning: true) == .hidden)
        return takeover
    }

    /// A normal quit, SIGTERM and turning the Dock off all end in the same restore.
    @Test func restoreGivesTheOwnerTheirValuesBack() {
        let dock = FakeDock()
        let takeover = takenOver(dock)
        #expect(dock.current == .hidden)
        #expect(dock.owner == 100)
        #expect(takeover.restore())
        #expect(dock.current == owners)
        #expect(dock.original == nil)
        #expect(dock.owner == nil)
    }

    @Test func restoringTwiceRestartsTheDockOnce() {
        let dock = FakeDock()
        let takeover = takenOver(dock)
        takeover.restore()
        let restarts = dock.restarts
        #expect(takeover.restore())
        #expect(dock.restarts == restarts)
    }

    @Test func absentKeysAreRemovedAgain() {
        let dock = FakeDock(DockHideSettings())
        let takeover = takenOver(dock)
        takeover.restore()
        #expect(dock.current == DockHideSettings())
    }

    /// After a crash the saved values are still there; the watchdog or the next launch restores them.
    @Test func aCrashMarkerLeadsToARestore() {
        let dock = FakeDock()
        _ = takenOver(dock)
        let decision = DockWatchdog.decide(
            parentIsGone: true, hasSavedSettings: dock.original != nil, parentPID: 100, takeoverOwner: dock.owner
        )
        #expect(decision == .restoreAndLeaveNote)
        #expect(DockRecovery.decide(markerExists: true, hasSavedSettings: true) == .restore)
        DockTakeover(store: dock).restore()
        #expect(dock.current == owners)
    }

    @Test func aFastRelaunchKeepsTheRealOriginals() {
        let dock = FakeDock()
        _ = takenOver(dock, pid: 100)
        let restarts = dock.restarts
        let second = takenOver(dock, pid: 200)
        #expect(dock.original == owners)
        #expect(dock.restarts == restarts)
        // The first run's watchdog leaves the newer run alone.
        let decision = DockWatchdog.decide(
            parentIsGone: true, hasSavedSettings: true, parentPID: 100, takeoverOwner: dock.owner
        )
        #expect(decision == .exitQuietly)
        second.restore()
        #expect(dock.current == owners)
    }

    @Test func leftoverHiddenValuesAreNeverSavedAsTheOriginals() {
        let dock = FakeDock(.hidden)
        let takeover = takenOver(dock)
        takeover.restore()
        #expect(dock.current == DockHideSettings())
    }

    @Test func withoutAWatchdogTheDockIsNotHidden() {
        let dock = FakeDock()
        #expect(DockTakeover(store: dock).takeOver(pid: 100, watchdogRunning: false) == .noWatchdog)
        #expect(dock.current == owners)
        #expect(dock.original == nil)
        #expect(dock.restarts == 0)
    }

    @Test func withoutAWatchdogAnEarlierTakeoverIsUndone() {
        let dock = FakeDock()
        let takeover = takenOver(dock)
        #expect(takeover.takeOver(pid: 100, watchdogRunning: false) == .noWatchdog)
        #expect(dock.current == owners)
    }

    @Test func aRefusedRestartLeavesTheDockAsItWas() {
        let dock = FakeDock()
        dock.refusesRestart = true
        #expect(DockTakeover(store: dock).takeOver(pid: 100, watchdogRunning: true) == .refused)
        #expect(dock.current == owners)
        // Kept until a restart goes through, so it can be tried again.
        #expect(dock.original == owners)
        dock.refusesRestart = false
        #expect(DockTakeover(store: dock).restore())
        #expect(dock.original == nil)
    }

    @Test func aFailedRestoreKeepsTheOriginalsForAnotherTry() {
        let dock = FakeDock()
        let takeover = takenOver(dock)
        dock.refusesWrite = true
        #expect(!takeover.restore())
        #expect(dock.original == owners)
        dock.refusesWrite = false
        #expect(takeover.restore())
        #expect(dock.current == owners)
    }

    @Test func forcedRestoreWorksWithNothingSaved() {
        let dock = FakeDock(.hidden)
        #expect(DockTakeover(store: dock).forceRestore())
        #expect(dock.current == DockHideSettings())
        #expect(dock.restarts == 1)
    }

    @Test func forcedRestoreDoesNotTouchTheOwnersOwnValues() {
        let dock = FakeDock()
        #expect(DockTakeover(store: dock).forceRestore())
        #expect(dock.current == owners)
    }

    @Test func autoHideTurnedOffWhileStandingInIsTurnedOnAgain() {
        let dock = FakeDock()
        let takeover = takenOver(dock)
        dock.current.autoHides = false
        takeover.keepHidden()
        #expect(dock.current == .hidden)
    }
}

struct DockSystemOptionsTests {
    @Test func absentKeysKeepTheMacOSDefaults() {
        #expect(DockSystemOptions { _ in nil } == DockSystemOptions())
    }

    @Test func theSystemDocksKeysAreRead() {
        let values: [String: Any] = ["minimize-to-application": true, "mineffect": "scale", "launchanim": false]
        let options = DockSystemOptions { values[$0] }
        #expect(options.minimizesIntoApp)
        #expect(options.effect == .scale)
        #expect(!options.animatesLaunches)
    }

    @Test func anUnknownEffectReadsAsGenie() {
        #expect(DockSystemOptions { $0 == "mineffect" ? "new" : nil }.effect == .genie)
    }
}

/// A fake app whose windows answer until it hangs.
private struct FakeWindows: DockWindowSource {
    var minimized: [Bool]
    /// Reading this window finds the app hung.
    var hangsAt: Int?

    func windows() throws(DockWindowTimeout) -> [Int] {
        Array(minimized.indices)
    }

    func isMinimized(_ window: Int) throws(DockWindowTimeout) -> Bool {
        if window == hangsAt {
            throw DockWindowTimeout()
        }
        return minimized[window]
    }

    func title(of window: Int) throws(DockWindowTimeout) -> String? {
        window == 0 ? "  Notes " : ""
    }

    func frame(of _: Int) throws(DockWindowTimeout) -> CGRect {
        .zero
    }
}

struct DockMinimizedTests {
    private let app = DockApp(path: "/Applications/Sample.app", name: "Sample")

    private func window(_ id: Int, pid: Int32 = 1) -> DockMinimizedWindow {
        DockMinimizedWindow(id: id, pid: pid, app: app)
    }

    @Test func severalWindowsKeepTheOrderTheyWereSeenIn() {
        var list = DockMinimizedList()
        list.update(pid: 1, windows: [window(1)])
        list.update(pid: 2, windows: [window(2, pid: 2)])
        list.update(pid: 1, windows: [window(3), window(1)])
        #expect(list.windows.map(\.id) == [1, 2, 3])
    }

    @Test func aWindowRestoredElsewhereAndAQuitAppGoAway() {
        var list = DockMinimizedList()
        list.update(pid: 1, windows: [window(1), window(2)])
        list.update(pid: 2, windows: [window(3, pid: 2)])
        list.update(pid: 1, windows: [window(2)])
        #expect(list.windows.map(\.id) == [2, 3])
        list.remove(pid: 2)
        #expect(list.windows.map(\.id) == [2])
    }

    @Test func aHungAppKeepsWhatWasKnown() {
        var list = DockMinimizedList()
        list.update(pid: 1, windows: [window(1)])
        #expect(DockMinimizedScan.read(FakeWindows(minimized: [true, true], hangsAt: 1)) == nil)
        list.update(pid: 1, windows: nil)
        #expect(list.windows.map(\.id) == [1])
    }

    @Test func onlyMinimizedWindowsAreReadAndBlankTitlesAreDropped() {
        let found = DockMinimizedScan.read(FakeWindows(minimized: [true, false, true]))
        #expect(found?.map(\.window) == [0, 2])
        #expect(found?.map(\.title) == ["Notes", nil])
    }

    @Test func intoTheAppOnlyWindowsWithoutATileStayInTheSection() {
        let other = DockApp(path: "/Applications/Other.app", name: "Other")
        let windows = [window(1), window(2), DockMinimizedWindow(id: 3, pid: 2, app: other)]
        let into = DockMinimizedSection(windows, intoApp: true, tiles: ["/Applications/Sample.app/"])
        #expect(into.counts == ["/Applications/Sample.app/": 2])
        #expect(into.section.map(\.id) == [3])
        let apart = DockMinimizedSection(windows, intoApp: false, tiles: [app.path])
        #expect(apart.section == windows)
        #expect(apart.counts.isEmpty)
    }
}
