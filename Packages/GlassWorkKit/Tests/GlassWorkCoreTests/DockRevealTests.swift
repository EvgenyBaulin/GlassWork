import CoreGraphics
import Foundation
@testable import GlassWorkCore
import Testing

/// Fake pointer and monotonic clock: no sleeps and no real displays or system preferences.
private struct DockRevealHarness {
    var now = 0.0
    var timing = DockRevealTiming()
    var state = DockRevealState()
    var input = DockRevealState.Input(
        pointer: CGPoint(x: 100, y: 200),
        displays: [.init(id: 1, frame: CGRect(x: 0, y: 0, width: 1000, height: 800))]
    )

    mutating func move(_ x: Double, _ y: Double) {
        input.pointer = CGPoint(x: x, y: y)
        update()
    }

    mutating func advance(_ seconds: Double) {
        now += seconds
        update()
    }

    mutating func update() {
        input.dockFrame = CGRect(x: 300, y: 4, width: 400, height: 80)
        state.update(input, now: now, timing: timing)
    }
}

struct DockRevealTests {
    @Test func originalDelayAndAnimationAreIndependent() {
        let defaults = DockRevealTiming()
        #expect(defaults.revealDelay == 0.5)
        #expect(defaults.animationDuration == 0.5)
        #expect(defaults.hideDelay == 0.1)
        let custom = DockRevealTiming(originalDelay: 1.25, timeModifier: 0.4)
        #expect(custom.revealDelay == 1.25)
        #expect(custom.animationDuration == 0.4)
        #expect(DockRevealTiming(originalDelay: 0, timeModifier: 0).animationDuration == 0)
        #expect(DockRevealTiming(originalDelay: .nan, timeModifier: -.infinity) == defaults)
        #expect(DockRevealTiming(originalDelay: -1, timeModifier: -1) == defaults)
    }

    @Test func stillPointerRevealsOnlyWhenTheOriginalDelayElapses() {
        var dock = DockRevealHarness()
        dock.timing = DockRevealTiming(originalDelay: 1.25)
        dock.move(50, 0)
        #expect(!dock.state.isRevealed)
        #expect(dock.state.pending?.deadline == 1.25)
        dock.advance(1)
        #expect(!dock.state.isRevealed)
        // Pointer events during the wait do not postpone the deadline.
        dock.move(90, 0)
        #expect(dock.state.pending?.deadline == 1.25)
        dock.advance(0.25)
        #expect(dock.state.isRevealed)
        #expect(dock.state.pending == nil)
    }

    @Test func leavingTheEdgeCancelsAndReturningStartsANewWait() {
        var dock = DockRevealHarness()
        dock.move(50, 0)
        dock.advance(0.25)
        dock.move(50, 3)
        #expect(dock.state.pending == nil)
        dock.advance(2)
        #expect(!dock.state.isRevealed)
        dock.move(50, 0)
        dock.advance(0.25)
        #expect(!dock.state.isRevealed)
        dock.advance(0.25)
        #expect(dock.state.isRevealed)
    }

    @Test(arguments: DockPosition.allCases)
    func theWholeEdgeRevealsAtEachPosition(position: DockPosition) {
        var dock = DockRevealHarness()
        dock.input.position = position
        switch position {
        case .bottom: dock.move(10, 0)
        case .left: dock.move(0, 10)
        case .right: dock.move(999, 10)
        }
        dock.advance(0.5)
        #expect(dock.state.isRevealed)
    }

    @Test(arguments: DockPosition.allCases)
    func pointsBeyondTheDisplayNeverReveal(position: DockPosition) {
        let screen = CGRect(x: -1000, y: -800, width: 1000, height: 800)
        for point in [CGPoint(x: -1001, y: -800), CGPoint(x: -500, y: -801), CGPoint(x: 1, y: -400)] {
            #expect(!DockAutoHide.touchesEdge(point, position: position, screen: screen))
        }
    }

    @Test func leavingTheBarHidesAfterTheSmallDelayAndReturningCancels() {
        var dock = DockRevealHarness()
        dock.move(500, 0)
        dock.advance(0.5)
        dock.move(500, 40)
        #expect(dock.state.pending == nil)
        dock.move(500, 200)
        dock.advance(0.05)
        #expect(dock.state.isRevealed)
        dock.move(500, 40)
        #expect(dock.state.pending == nil)
        dock.advance(1)
        #expect(dock.state.isRevealed)
        dock.move(500, 200)
        dock.advance(0.11)
        #expect(!dock.state.isRevealed)
    }

    @Test func twoSideBySideDisplaysAndNegativeOrigins() {
        var dock = DockRevealHarness()
        dock.input.displays.append(.init(id: 2, frame: CGRect(x: -1200, y: -200, width: 1200, height: 900)))
        dock.move(-1000, -200)
        dock.advance(0.5)
        #expect(dock.state.displayID == 2)
        #expect(dock.state.isRevealed)
        dock.move(100, 0)
        dock.advance(0.5)
        #expect(dock.state.displayID == 1)
    }

    @Test func stackedDisplaysUseTheExposedBottomAndRejectTheirSharedBoundary() {
        var dock = DockRevealHarness()
        dock.input.displays.append(.init(id: 2, frame: CGRect(x: -200, y: -800, width: 800, height: 800)))
        dock.move(100, 0)
        dock.advance(1)
        #expect(!dock.state.isRevealed)
        // The uncovered part of the upper display's bottom is still an edge.
        dock.move(900, 0)
        dock.advance(0.5)
        #expect(dock.state.displayID == 1)
        #expect(dock.state.isRevealed)
        dock.move(-100, -800)
        dock.advance(0.5)
        #expect(dock.state.displayID == 2)
    }

    @Test func sideDocksIgnoreSharedEdges() {
        let displays = [
            DockRevealDisplay(id: 1, frame: CGRect(x: -1000, y: 0, width: 1000, height: 800)),
            DockRevealDisplay(id: 2, frame: CGRect(x: 0, y: 0, width: 1000, height: 800)),
        ]
        func edge(_ x: Double, _ position: DockPosition) -> UInt32? {
            DockRevealEdge.display(
                at: CGPoint(x: x, y: 100),
                position: position,
                displays: displays,
                separateSpaces: true
            )
        }
        #expect(edge(-1000, .left) == 1)
        #expect(edge(0, .left) == nil)
        #expect(edge(-1, .right) == nil)
        #expect(edge(999, .right) == 2)
    }

    @Test func theJoinBetweenBottomEdgesBelongsToTheDisplayContainingThePointer() {
        let displays = [
            DockRevealDisplay(id: 1, frame: CGRect(x: -1000, y: 0, width: 1000, height: 800)),
            DockRevealDisplay(id: 2, frame: CGRect(x: 0, y: 0, width: 1000, height: 800)),
        ]
        #expect(DockRevealEdge.display(
            at: .zero,
            position: .bottom,
            displays: displays,
            separateSpaces: true
        ) == 2)
    }

    @Test func disablingSeparateSpacesReturnsAnAlwaysVisibleDockToThePrimaryDisplay() {
        var dock = DockRevealHarness()
        dock.input.autoHides = false
        dock.input.displays.append(.init(id: 2, frame: CGRect(x: 1000, y: 0, width: 1000, height: 800)))
        dock.move(1200, 0)
        dock.advance(0.5)
        #expect(dock.state.displayID == 2)
        dock.input.separateSpaces = false
        dock.update()
        #expect(dock.state.displayID == 1)
        #expect(dock.state.isRevealed)
    }

    @Test func sharedSpacesRestrictRevealToThePrimaryDisplay() {
        var dock = DockRevealHarness()
        dock.input.separateSpaces = false
        dock.input.displays.append(.init(id: 2, frame: CGRect(x: 1000, y: 0, width: 1000, height: 800)))
        dock.move(1200, 0)
        dock.advance(1)
        #expect(!dock.state.isRevealed)
        #expect(dock.state.displayID == 1)
    }

    @Test func unplugCancelsThePendingDestinationAndRehomesTheDock() {
        var dock = DockRevealHarness()
        dock.input.displays.append(.init(id: 2, frame: CGRect(x: 1000, y: 0, width: 1000, height: 800)))
        dock.move(1200, 0)
        dock.advance(0.25)
        dock.input.displays.removeLast()
        dock.advance(0.5)
        #expect(dock.state.pending == nil)
        #expect(dock.state.displayID == 1)
        #expect(!dock.state.isRevealed)
        dock.input.displays = [.init(id: 3, frame: CGRect(x: -1000, y: -800, width: 1000, height: 800))]
        dock.move(-500, -800)
        dock.advance(0.5)
        #expect(dock.state.displayID == 3)
        #expect(dock.state.isRevealed)
        dock.input.displays = []
        dock.update()
        #expect(dock.state.displayID == nil)
        #expect(!dock.state.isRevealed)
    }

    @Test func anUnpluggedVisibleDisplayDoesNotRemainTheTarget() {
        var dock = DockRevealHarness()
        dock.input.autoHides = false
        dock.update()
        #expect(dock.state.isRevealed)
        dock.input.displays = [.init(id: 2, frame: CGRect(x: 1000, y: 0, width: 1000, height: 800))]
        dock.update()
        #expect(dock.state.displayID == 2)
        #expect(dock.state.isRevealed)
    }

    @Test(arguments: [DockRevealHolds.menu, .popup, .widget, .drag, .launch])
    func eachInteractionHoldsTheDockOnItsDisplay(hold: DockRevealHolds) {
        var dock = DockRevealHarness()
        dock.move(500, 0)
        dock.advance(0.5)
        dock.input.holds = hold
        dock.input.displays.append(.init(id: 2, frame: CGRect(x: 1000, y: 0, width: 1000, height: 800)))
        dock.move(1200, 0)
        dock.advance(2)
        #expect(dock.state.isRevealed)
        #expect(dock.state.displayID == 1)
        #expect(dock.state.pending == nil)
        dock.move(500, 400)
        dock.input.holds = []
        dock.update()
        dock.advance(0.11)
        #expect(!dock.state.isRevealed)
    }

    @Test func draggingToTheEdgeRevealsAndReleasingAwayHides() {
        var dock = DockRevealHarness()
        dock.input.holds = .drag
        dock.move(50, 200)
        #expect(!dock.state.isRevealed)
        dock.move(50, 0)
        dock.advance(0.5)
        #expect(dock.state.isRevealed)
        dock.move(50, 400)
        dock.advance(1)
        #expect(dock.state.isRevealed)
        dock.input.holds = []
        dock.update()
        dock.advance(0.11)
        #expect(!dock.state.isRevealed)
    }

    @Test func fullScreenHidesAnAlwaysVisibleDockAndStillHonoursEdgeDelay() {
        var dock = DockRevealHarness()
        dock.input.autoHides = false
        dock.update()
        #expect(dock.state.isRevealed)
        dock.input.displays[0].isFullScreen = true
        dock.input.holds = .widget
        dock.update()
        #expect(!dock.state.isRevealed)
        dock.move(20, 0)
        dock.advance(0.25)
        #expect(!dock.state.isRevealed)
        dock.advance(0.25)
        #expect(dock.state.isRevealed)
        dock.move(50, 400)
        dock.advance(1)
        #expect(dock.state.isRevealed)
        dock.input.holds = []
        dock.update()
        dock.advance(0.11)
        #expect(!dock.state.isRevealed)
        dock.input.displays[0].isFullScreen = false
        dock.update()
        #expect(dock.state.isRevealed)
    }

    @Test func onlyTheSelectedFullScreenDisplayAffectsVisibility() {
        var dock = DockRevealHarness()
        dock.input.autoHides = false
        dock.input.displays.append(.init(
            id: 2,
            frame: CGRect(x: 1000, y: 0, width: 1000, height: 800),
            isFullScreen: true
        ))
        dock.update()
        #expect(dock.state.isRevealed)
        dock.move(1200, 0)
        dock.advance(0.5)
        #expect(dock.state.displayID == 2)
        #expect(dock.state.isRevealed)
        dock.move(1300, 400)
        dock.advance(0.11)
        #expect(!dock.state.isRevealed)
    }

    @Test func lockCancelsARevealAndWakeCannotOverrideTheRemainingPause() {
        var dock = DockRevealHarness()
        dock.move(100, 0)
        dock.input.pauseReasons = [.sleeping, .locked]
        dock.advance(1)
        #expect(dock.state.pending == nil)
        dock.input.pauseReasons.remove(.sleeping)
        dock.advance(1)
        #expect(!dock.state.isRevealed)
        dock.input.pauseReasons = []
        dock.update()
        dock.advance(0.5)
        #expect(dock.state.isRevealed)
    }

    @Test func reducedMotionUsesOnlyOpacityAndZeroDurationIsImmediate() {
        let normal = DockRevealTiming()
        #expect(normal.animation(reduceMotion: false) == .slide)
        #expect(normal.animation(reduceMotion: true) == .fade)
        #expect(DockRevealTiming(timeModifier: 0).animation(reduceMotion: true) == .immediate)
    }

    @Test func autoHideShortcutStartsUnsetAndCanBeAssigned() throws {
        // ⌥⌘D is the system Dock's own auto-hide key.
        #expect(ShortcutAction.dockAutoHide.defaultShortcut == nil)
        var settings = ShortcutSettings()
        let alternative = GlobalShortcut([.control, .option], .letterD)
        settings.set(.dockAutoHide, to: alternative)
        let decoded = try JSONDecoder().decode(ShortcutSettings.self, from: JSONEncoder().encode(settings))
        #expect(decoded.shortcut(for: .dockAutoHide) == alternative)
    }
}
