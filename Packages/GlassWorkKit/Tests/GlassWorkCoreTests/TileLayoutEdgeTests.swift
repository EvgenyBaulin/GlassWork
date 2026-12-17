import CoreGraphics
@testable import GlassWorkCore
import Testing

struct TileLayoutEdgeTests {
    @Test(arguments: [0, 1, 2, 3, 10000, Int.max])
    func largeStepsWrapThroughTheHalfCycle(step: Int) {
        for layout in [TileLayout.leftHalf, .rightHalf, .topHalf, .bottomHalf] {
            #expect(layout.region(step: step) == layout.region(step: step % 3))
        }
        #expect(TileLayout.fullScreen.region(step: step) == TileLayout.fullScreen.region())
    }

    @Test func fractionalOuterEdgesArePreservedAndSharedEdgesRoundTogether() {
        let visible = CGRect(x: -100.25, y: 50.75, width: 1001.5, height: 701.5)
        let left = TileLayout.leftHalf.region().frame(in: visible)
        let right = TileLayout.rightHalf.region().frame(in: visible)
        #expect(left.minX == visible.minX && right.maxX == visible.maxX)
        #expect(left.maxX == right.minX)
        #expect(left.minY == visible.minY && left.maxY == visible.maxY)
        #expect(left.width + right.width == visible.width)
        let top = TileLayout.topHalf.region().frame(in: visible)
        let bottom = TileLayout.bottomHalf.region().frame(in: visible)
        #expect(top.minY == bottom.maxY)
        #expect(top.maxY == visible.maxY && bottom.minY == visible.minY)
    }

    @Test func zeroAndVeryLargeFramesRemainConsistent() {
        #expect(TileLayout.fullScreen.region().frame(in: .zero) == .zero)
        let large = CGRect(x: -1_000_000, y: -2_000_000, width: 4_000_000, height: 3_000_000)
        #expect(TileLayout.fullScreen.region().frame(in: large) == large)
        let left = TileTarget(.leftHalf).frame(in: large)
        let right = TileTarget(.rightHalf).frame(in: large)
        #expect(left.maxX == right.minX)
        #expect(left.union(right) == large)
    }
}
