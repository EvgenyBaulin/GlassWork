import CoreGraphics
@testable import GlassWorkCore
import Testing

struct ScreenFitTests {
    /// Visible frames of real set-ups: 13-inch at the default and at "More Space", an external 720p screen and two
    /// large ones, each below a menu bar and above a system Dock.
    static let screens: [CGRect] = [
        CGRect(x: 0, y: 70, width: 1280, height: 775 - 70),
        CGRect(x: 0, y: 85, width: 1470, height: 920 - 85),
        CGRect(x: 0, y: 70, width: 1280, height: 720 - 24 - 70),
        CGRect(x: 0, y: 90, width: 2560, height: 1415 - 90),
        CGRect(x: 0, y: 95, width: 3008, height: 1667 - 95),
    ]

    @Test(arguments: screens)
    func panelsStayInside(visible: CGRect) {
        for anchor in [-50.0, 0, 640, visible.maxX, visible.maxX + 100] {
            let size = CGSize(width: 340, height: 5000)
            let frame = ScreenFit.panelFrame(size: size, anchorMidX: anchor, visible: visible)
            #expect(visible.contains(frame))
            #expect(frame.maxY <= visible.maxY - ScreenFit.panelGap)
            #expect(abs(frame.height - ScreenFit.maxPanelHeight(visible: visible)) < 0.001)
        }
    }

    @Test(arguments: screens)
    func besideFlipsAndShifts(visible: CGRect) {
        let size = CGSize(width: 340, height: 600)
        for anchor in [
            CGRect(x: visible.minX + 20, y: visible.maxY - 200, width: 170, height: 170),
            CGRect(x: visible.maxX - 190, y: visible.maxY - 200, width: 170, height: 170),
            CGRect(x: visible.midX, y: visible.minY - 40, width: 170, height: 170),
        ] {
            let frame = ScreenFit.besideFrame(size: size, anchor: anchor, visible: visible)
            #expect(visible.contains(frame))
        }
    }

    @Test(arguments: screens)
    func peekGoesToTheSideWithRoomAndStaysInside(visible: CGRect) {
        let size = CGSize(width: 360, height: 360)
        let panels = [
            CGRect(x: visible.maxX - 400, y: visible.maxY - 500, width: 340, height: 480),
            CGRect(x: visible.minX + 20, y: visible.maxY - 500, width: 340, height: 480),
        ]
        for panel in panels {
            for rowY in [visible.minY - 50, panel.midY, visible.maxY + 50] {
                let frame = ScreenFit.peekFrame(size: size, panel: panel, rowMidY: rowY, visible: visible)
                #expect(visible.contains(frame))
            }
        }
        let near = ScreenFit.peekFrame(size: size, panel: panels[0], rowMidY: panels[0].midY, visible: visible)
        #expect(near.maxX <= panels[0].minX)
        let far = ScreenFit.peekFrame(size: size, panel: panels[1], rowMidY: panels[1].midY, visible: visible)
        #expect(far.minX >= panels[1].maxX)
        #expect(abs(near.midY - panels[0].midY) < 0.5)
    }

    @Test(arguments: screens)
    func belowPointKeepsInside(visible: CGRect) {
        let size = CGSize(width: 300, height: 4000)
        for point in [CGPoint(x: visible.minX, y: visible.minY), CGPoint(x: visible.maxX, y: visible.maxY)] {
            #expect(visible.contains(ScreenFit.belowPointFrame(size: size, point: point, visible: visible)))
        }
    }

    @Test(arguments: screens)
    func centredWindowsStayInside(visible: CGRect) {
        let size = CGSize(width: 520, height: 3000)
        #expect(visible.contains(ScreenFit.centredFrame(size: size, topShare: 0.8, visible: visible)))
        #expect(visible.contains(ScreenFit.centredFrame(size: size, bottomShare: 0.15, visible: visible)))
        let small = CGSize(width: 300, height: 60)
        let frame = ScreenFit.centredFrame(size: small, topShare: 0.8, visible: visible)
        #expect(abs(frame.maxY - (visible.minY + visible.height * 0.8)) < 0.001)
    }

    @Test(arguments: screens)
    func cardsFitAboveTheBar(visible: CGRect) {
        let height = ScreenFit.maxCardHeight(visible: visible, barEdge: visible.minY + 90, isVertical: false)
        #expect(height <= visible.maxY - ScreenFit.margin - (visible.minY + 90))
        #expect(ScreenFit.maxCardHeight(visible: visible, barEdge: nil, isVertical: true) <= visible.height)
        let side = ScreenFit.maxCardWidth(visible: visible, barEdge: 90, isVertical: true, atRight: false)
        #expect(side <= visible.width)
    }

    @Test(arguments: screens)
    func mainWindowFits(visible: CGRect) {
        let sizes = ScreenFit.mainWindow(visible: visible)
        #expect(sizes.minimum.width <= visible.width && sizes.minimum.height <= visible.height)
        #expect(sizes.initial.width <= visible.width - 2 * ScreenFit.margin)
        #expect(sizes.initial.height <= visible.height - 2 * ScreenFit.margin)
        #expect(sizes.initial.width >= sizes.minimum.width && sizes.initial.height >= sizes.minimum.height)
    }

    @Test
    func designSizeIsKeptOnARoomyScreen() {
        let sizes = ScreenFit.mainWindow(visible: CGRect(x: 0, y: 0, width: 1470, height: 900))
        #expect(sizes.minimum == CGSize(width: 760, height: 540))
        #expect(sizes.initial == CGSize(width: 900, height: 640))
    }
}

struct DockScreenFitTests {
    private static func apps(_ count: Int) -> [DockItem] {
        (0 ..< count).map { .app(DockApp(path: "/Applications/App\($0).app", name: "App \($0)")) }
    }

    /// Room the app measures: the screen's width less the gap at both ends and the growth of magnified icons.
    private static func room(_ width: Double, _ settings: DockSettings) -> Double {
        width - 2 * DockBarLayout.screenGap - 2 * ceil(DockMagnification.reach) * DockBarLayout.growth(settings)
    }

    /// Icons shrink before the bar outgrows the screen, down to a floor; a bar of apps never overflows it.
    @Test(arguments: [1280.0, 1470, 2560, 3008], [5, 20, 40, 80])
    func barShrinksToTheScreen(width: Double, count: Int) {
        let settings = DockSettings()
        let length = Self.room(width, settings)
        let arrangement = DockArrangement(items: Self.apps(count), iconSize: settings.iconSize, length: length)
        let rest = DockBarLayout.restWidth(count: arrangement.slots.count, base: arrangement.iconSize)
        #expect(arrangement.iconSize >= DockArrangement.smallestIcon)
        if arrangement.iconSize > DockArrangement.smallestIcon {
            #expect(rest <= length + 0.5, "\(count) apps on \(width): \(rest) of \(length)")
        }
    }

    /// The window of a bar with a folder open is never larger than what the screen leaves.
    @Test(arguments: [(1280.0, 626.0), (1280, 705), (2560, 1325)], DockPosition.allCases)
    func windowStaysOnTheScreen(screen: (Double, Double), position: DockPosition) {
        var settings = DockSettings()
        settings.position = position
        settings.iconSize = 64
        settings.magnifiedSize = 120
        let limit = CGSize(width: screen.0, height: screen.1)
        for space in [DockSpace.rest, .magnified, .folder] {
            let size = DockBarLayout.windowSize(for: space, count: 24, settings: settings, limit: limit)
            #expect(size.width <= limit.width && size.height <= limit.height, "\(position) \(space): \(size)")
        }
    }

    @Test
    func scrollListsShrinkWithTheRoom() {
        #expect(ScreenFit.scrollHeight(design: 300, chrome: 150, room: nil) == 300)
        #expect(ScreenFit.scrollHeight(design: 300, chrome: 150, room: 700) == 300)
        #expect(ScreenFit.scrollHeight(design: 300, chrome: 150, room: 400) == 250)
        #expect(ScreenFit.scrollHeight(design: 300, chrome: 150, room: 200) == 120)
    }
}

struct IslandScreenFitTests {
    private func geometry(height: Double) -> IslandGeometry {
        IslandGeometry(screen: IslandScreen(
            frame: CGRect(x: 0, y: 0, width: 1280, height: height), safeAreaTop: 0, menuBarHeight: 24
        ))
    }

    @Test(arguments: [720.0, 800, 956, 1415, 1667])
    func expandedIslandStaysOnTheScreen(height: Double) {
        let island = geometry(height: height)
        #expect(island.maxExpandedHeight <= 420)
        #expect(island.maxExpandedHeight <= height * 0.6)
        let frame = island.expandedFrame(size: CGSize(width: 480, height: island.maxExpandedHeight))
        #expect(frame.minY >= 0 && frame.maxY <= height)
    }
}
