import CoreGraphics
import Foundation
@testable import GlassWorkCore
import Testing

struct TileDragTests {
    /// A 1512 × 982 screen with a 185 × 32 notch.
    private let notch = CGRect(x: 663.5, y: 950, width: 185, height: 32)

    private var card: CGRect {
        let size = TileDropGrid.cardSize(notchHeight: notch.height)
        return CGRect(
            x: notch.midX - size.width / 2,
            y: notch.maxY - size.height,
            width: size.width,
            height: size.height
        )
    }

    @Test func gridHoldsEveryLayoutInsideTheCardWithoutOverlap() {
        let cells = TileLayout.allCases.map { TileDropGrid.cell($0, card: card, notchHeight: notch.height) }
        #expect(TileDropGrid.rows.flatMap(\.self) == TileLayout.allCases)
        #expect(cells.allSatisfy { card.contains($0) && $0.maxY < notch.minY })
        for (index, cell) in cells.enumerated() {
            #expect(!cells.dropFirst(index + 1).contains { $0.intersects(cell) })
        }
        let inner = card.insetBy(dx: TileDropGrid.margin, dy: TileDropGrid.margin)
        let union = cells.reduce(CGRect.null) { $0.union($1) }
        #expect(union.minX == inner.minX && union.maxX == inner.maxX && union.minY == inner.minY)
    }

    @Test func thePointerFindsTheLayoutUnderIt() {
        for layout in TileLayout.allCases {
            let cell = TileDropGrid.cell(layout, card: card, notchHeight: notch.height)
            let middle = CGPoint(x: cell.midX, y: cell.midY)
            #expect(TileDropGrid.layout(at: middle, card: card, notchHeight: notch.height) == layout)
        }
        let first = TileDropGrid.cell(.leftHalf, card: card, notchHeight: notch.height)
        let gap = CGPoint(x: first.maxX + TileDropGrid.spacing / 2, y: first.midY)
        #expect(TileDropGrid.layout(at: gap, card: card, notchHeight: notch.height) == nil)
        let header = CGPoint(x: card.midX, y: notch.minY - 20)
        #expect(TileDropGrid.layout(at: header, card: card, notchHeight: notch.height) == nil)
    }

    @Test func theCardOpensOnlyAtTheTopMiddle() {
        let open = TileDropGrid.openZone(notch: notch)
        let watch = TileDropGrid.watchZone(notch: notch)
        // Pushed against the top edge, under the notch and just beside it.
        #expect(open.contains(CGPoint(x: notch.midX, y: 982)))
        #expect(open.contains(CGPoint(x: notch.minX - 60, y: 960)))
        #expect(!open.contains(CGPoint(x: notch.midX, y: 930)))
        #expect(!open.contains(CGPoint(x: notch.minX - 100, y: 975)))
        #expect(watch.contains(open))
        #expect(watch.contains(CGPoint(x: notch.midX, y: 890)))
        #expect(!watch.contains(CGPoint(x: notch.midX, y: 870)))
        #expect(!watch.contains(CGPoint(x: 100, y: 975)))
    }

    @Test func aScreenWithoutANotchHasTheSameZonesAroundItsMiddle() {
        let virtual = CGRect(x: 960, y: 1056, width: 0, height: 24)
        #expect(TileDropGrid.openZone(notch: virtual).contains(CGPoint(x: 1000, y: 1080)))
        #expect(!TileDropGrid.openZone(notch: virtual).contains(CGPoint(x: 1100, y: 1080)))
    }

    private func verdict(
        pointer: (Double, Double), window: (Double, Double), size: Double = 0, isDragSession: Bool = false
    ) -> TileDragRule.Verdict {
        let first = TileDragSample(
            pointer: CGPoint(x: 700, y: 900), window: CGRect(x: 300, y: 300, width: 800, height: 600)
        )
        let now = TileDragSample(
            pointer: CGPoint(x: 700 + pointer.0, y: 900 + pointer.1),
            window: CGRect(x: 300 + window.0, y: 300 + window.1, width: 800 + size, height: 600)
        )
        return TileDragRule.verdict(first: first, now: now, isDragSession: isDragSession)
    }

    @Test func aWindowThatTravelsWithThePointerIsBeingDragged() {
        #expect(verdict(pointer: (40, 20), window: (40, 20)) == .window)
        // Read a moment late.
        #expect(verdict(pointer: (60, 10), window: (45, 8)) == .window)
        // Stopped by the menu bar while the pointer goes on up.
        #expect(verdict(pointer: (30, 50), window: (30, 4)) == .window)
    }

    @Test func otherDragsAreLeftAlone() {
        #expect(verdict(pointer: (40, 20), window: (40, 20), isDragSession: true) == .other)
        #expect(verdict(pointer: (40, 0), window: (0, 0), size: 40) == .other)
        #expect(verdict(pointer: (60, 0), window: (0, 0)) == .other)
    }

    @Test func tooLittleMovementDecidesNothing() {
        #expect(verdict(pointer: (10, 2), window: (0, 0)) == .undecided)
        // Straight up under the menu bar: the window cannot follow yet.
        #expect(verdict(pointer: (0, 40), window: (0, 0)) == .undecided)
        // The window moves by itself, not with the pointer.
        #expect(verdict(pointer: (0, 0), window: (200, 0)) == .undecided)
    }

    @Test func dropTakesTheFirstStepOnThatDisplay() {
        let display = TileDisplay(
            frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 950)
        )
        let plan = TilePlanner(displays: [display]).drop(.leftHalf, on: display)
        #expect(plan.frame == CGRect(x: 0, y: 0, width: 756, height: 950))
        #expect(plan.tile == TileTarget(.leftHalf))
        #expect(plan.display == display)
    }

    @Test func draggingIsOfferedOnlyWithWindowTilesOn() throws {
        var settings = WindowTilesSettings()
        #expect(settings.dragsToIsland && !settings.offersDragToIsland)
        settings.isEnabled = true
        #expect(settings.offersDragToIsland)
        settings.dragsToIsland = false
        #expect(!settings.offersDragToIsland)
        let old = try JSONDecoder().decode(WindowTilesSettings.self, from: Data(#"{"isEnabled":true}"#.utf8))
        #expect(old.offersDragToIsland)
    }
}
