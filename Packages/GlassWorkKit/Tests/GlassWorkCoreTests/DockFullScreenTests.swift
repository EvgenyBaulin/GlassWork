import CoreGraphics
@testable import GlassWorkCore
import Testing

struct DockFullScreenTests {
    private let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)

    @Test func aFrontWindowFillingTheScreenCovers() {
        let windows = [DockFullScreen.Window(pid: 7, layer: 0, bounds: screen)]

        #expect(DockFullScreen.covers(windows, screen: screen, frontPID: 7))
    }

    @Test func aZoomedWindowLeavesTheMenuBarAndDoesNotCover() {
        let zoomed = CGRect(x: 0, y: 33, width: 1512, height: 949)

        #expect(!DockFullScreen.covers([.init(pid: 7, layer: 0, bounds: zoomed)], screen: screen, frontPID: 7))
    }

    @Test func onlyTheFrontAppsNormalWindowsCount() {
        let windows = [
            DockFullScreen.Window(pid: 8, layer: 0, bounds: screen),
            DockFullScreen.Window(pid: 7, layer: 25, bounds: screen),
        ]

        #expect(!DockFullScreen.covers(windows, screen: screen, frontPID: 7))
    }

    @Test func anotherScreenDoesNotCount() {
        let other = CGRect(x: 1512, y: 0, width: 1920, height: 1080)

        #expect(!DockFullScreen.covers([.init(pid: 7, layer: 0, bounds: other)], screen: screen, frontPID: 7))
    }

    @Test(arguments: [
        CGRect(x: 1512, y: 0, width: 1920, height: 1080),
        CGRect(x: -1920, y: 0, width: 1920, height: 1080),
        CGRect(x: 0, y: 982, width: 1920, height: 1080),
    ])
    func fullScreenOnlyCoversItsDisplay(other: CGRect) {
        let cgOther = ScreenSpace.flipped(other, primaryHeight: screen.height)
        let windows = [DockFullScreen.Window(pid: 7, layer: 0, bounds: cgOther)]
        #expect(DockFullScreen.covers(windows, screen: cgOther, frontPID: 7))
        #expect(!DockFullScreen.covers(windows, screen: screen, frontPID: 7))
        #expect(DockFullScreen.containsFullScreenWindow(other, screen: other))
        #expect(!DockFullScreen.containsFullScreenWindow(other, screen: screen))
    }

    @Test func subpixelBoundsCountButMenuBarInsetsDoNot() {
        let bounds = screen.insetBy(dx: 0.25, dy: 0.25)
        #expect(DockFullScreen.covers([.init(pid: 7, layer: 0, bounds: bounds)], screen: screen, frontPID: 7))
        #expect(!DockFullScreen.containsFullScreenWindow(nil, screen: screen))
        #expect(!DockFullScreen.containsFullScreenWindow(.zero, screen: screen))
    }

    @Test func keyboardFocusOnAnotherDisplayDoesNotUnhideTheDock() {
        let other = CGRect(x: 1512, y: 0, width: 1920, height: 1080)
        let windows = [
            DockFullScreen.Window(pid: 8, layer: 0, bounds: other.insetBy(dx: 100, dy: 100)),
            DockFullScreen.Window(pid: 7, layer: 0, bounds: screen),
        ]
        #expect(DockFullScreen.coversDisplay(windows, screen: screen))
        #expect(!DockFullScreen.coversDisplay(windows, screen: other))
    }

    @Test func normalFrontWindowAndTransparentWindowsDoNotCount() {
        let normal = DockFullScreen.Window(pid: 8, layer: 0, bounds: screen.insetBy(dx: 100, dy: 100))
        let full = DockFullScreen.Window(pid: 7, layer: 0, bounds: screen)
        let invisible = DockFullScreen.Window(pid: 9, layer: 0, bounds: screen, alpha: 0)
        #expect(!DockFullScreen.coversDisplay([normal, full], screen: screen))
        #expect(DockFullScreen.coversDisplay([invisible, full], screen: screen))
        #expect(!DockFullScreen.coversDisplay([invisible], screen: screen))
    }

    @Test func aDialogOverTheFullScreenWindowKeepsTheDockHidden() {
        let windows = [
            DockFullScreen.Window(pid: 7, layer: 0, bounds: screen.insetBy(dx: 300, dy: 300)),
            DockFullScreen.Window(pid: 7, layer: 0, bounds: screen),
        ]
        #expect(DockFullScreen.coversDisplay(windows, screen: screen))
    }

    @Test func splitViewCoversOnlyItsOwnDisplay() {
        let shifted = CGRect(x: -1512, y: -982, width: 1512, height: 982)
        let windows = [
            DockFullScreen.Window(
                pid: 7,
                layer: 0,
                bounds: CGRect(x: -1512, y: -982, width: 700, height: 982)
            ),
            DockFullScreen.Window(
                pid: 8,
                layer: 0,
                bounds: CGRect(x: -802, y: -982, width: 802, height: 982)
            ),
        ]
        #expect(DockFullScreen.coversDisplay(windows, screen: shifted))
        #expect(!DockFullScreen.coversDisplay(windows, screen: screen))
        let tiled = windows.map {
            DockFullScreen.Window(
                pid: $0.pid,
                layer: 0,
                bounds: CGRect(x: $0.bounds.minX, y: -950, width: $0.bounds.width, height: 950)
            )
        }
        #expect(!DockFullScreen.coversDisplay(tiled, screen: shifted))
    }

    @Test func aSplitViewDialogKeepsTheDockHiddenButAnUnrelatedFrontWindowDoesNot() {
        let tiles = [
            DockFullScreen.Window(pid: 7, layer: 0, bounds: CGRect(x: 0, y: 0, width: 750, height: 982)),
            DockFullScreen.Window(pid: 8, layer: 0, bounds: CGRect(x: 760, y: 0, width: 752, height: 982)),
        ]
        let dialog = DockFullScreen.Window(pid: 7, layer: 0, bounds: screen.insetBy(dx: 400, dy: 300))
        let unrelated = DockFullScreen.Window(pid: 9, layer: 0, bounds: dialog.bounds)
        #expect(DockFullScreen.coversDisplay([dialog] + tiles, screen: screen))
        #expect(!DockFullScreen.coversDisplay([unrelated] + tiles, screen: screen))
    }

    @Test func aLaunchCannotRevealAFullScreenDockButTheEdgeCan() {
        #expect(!DockAutoHide.isRevealed(
            autoHides: true, wasRevealed: false, isOverDock: true, touchesEdge: false,
            isHeld: true, isFullScreen: true
        ))
        #expect(DockAutoHide.isRevealed(
            autoHides: true, wasRevealed: false, isOverDock: false, touchesEdge: true,
            isHeld: false, isFullScreen: true
        ))
    }

    @Test func leavingFullScreenRestoresAnAlwaysVisibleDock() {
        #expect(DockAutoHide.isRevealed(
            autoHides: false, wasRevealed: false, isOverDock: false, touchesEdge: false,
            isHeld: false, isFullScreen: false
        ))
    }
}
