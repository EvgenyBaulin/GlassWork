import Foundation
import GlassWorkCore
@testable import GlassWorkUI
import Testing

struct LayoutBoundaryTests {
    /// (slack, give, expected shift): a layout grows freely and shrinks no further than its gaps allow.
    @Test(arguments: [
        (CGFloat(-100), CGFloat(10), CGFloat(-10)),
        (-20, 0, 0),
        (-10, 10, -10),
        (0, 40, 0),
        (100, 0, 100),
    ])
    func frameShiftHonoursCompressionBudget(slack: CGFloat, give: CGFloat, expected: CGFloat) {
        let shift = FrameShift(
            slack: WidgetSlack(width: slack, height: slack),
            give: CGSize(width: give, height: give)
        )
        #expect(shift == FrameShift(wide: expected, high: expected))
    }

    @Test(arguments: [1, 3, 5], [-2, -1, 0, 1, 2])
    func widgetRowsChangeOnlyAtPitchBoundary(base: Int, extra: Int) {
        let pitch: CGFloat = 24
        let before = WidgetSlack(height: CGFloat(extra) * pitch - 4.01)
        let boundary = WidgetSlack(height: CGFloat(extra) * pitch - 4)
        #expect(before.rows(base: base, pitch: pitch) == max(base + extra - 1, 1))
        #expect(boundary.rows(base: base, pitch: pitch) == max(base + extra, 1))
    }

    @Test(arguments: [-5.0, 0, 0.00001, 1, 100], [false, true])
    func chartPeakUsesIndependentOrSharedScale(value: Double, shared: Bool) {
        let now = Date(timeIntervalSince1970: 1000)
        let series = [value, 10].enumerated().map { index, value in
            ChartSeries(
                id: "\(index)",
                title: "Series",
                color: .blue,
                points: [.init(date: now, value: value)],
                format: { String($0) }
            )
        }
        #expect(ChartAxisLayout.peak(of: 0, in: series, sharedScale: shared)
            == max(shared ? max(value, 10) : value, 0.0001))
        #expect(ChartAxisLayout.peak(of: 1, in: series, sharedScale: shared)
            == (shared ? max(value, 10) : 10))
    }

    @Test(arguments: [(CGFloat(49.9), false), (50, false), (50.1, true)])
    func tooltipMovesAboveOnlyPastTheMiddle(cursor: CGFloat, above: Bool) {
        #expect(TooltipPlacement.opensAbove(cursorY: cursor, container: 100) == above)
    }
}
