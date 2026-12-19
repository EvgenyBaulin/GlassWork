import AppKit
import GlassWorkCore
@testable import GlassWorkUI
import SnapshotTesting
import SwiftUI
import Testing

/// Pixel snapshots depend on the exact macOS and Xcode version, so they run locally only.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct ChartSnapshotTests {
    private func points(_ values: [Double]) -> [History<Double>.Point] {
        var history = History<Double>(capacity: values.count)
        for (index, value) in values.enumerated() {
            history.append(value, at: Date(timeIntervalSince1970: 1_800_000_000 + Double(index) * 2))
        }
        return history.points
    }

    private func snapshot(_ view: some View, width: CGFloat, height: CGFloat, name: String) {
        let host = NSHostingView(rootView: view.environment(\.colorScheme, .dark).background(Color(white: 0.12)))
        host.frame = CGRect(x: 0, y: 0, width: width, height: height)
        host.appearance = NSAppearance(named: .darkAqua)
        let record = ProcessInfo.processInfo.environment["GW_RECORD_SNAPSHOTS"] != nil
        withSnapshotTesting(record: record ? .all : .missing) {
            assertSnapshot(of: host, as: .image(precision: 0.98), named: name)
        }
    }

    @Test func tooltipShowsEverySeries() {
        let tooltip = ChartTooltip(date: Date(timeIntervalSince1970: 1_800_000_000), rows: [
            .init(id: "down", title: "Download", value: "12.4 MB/s", color: Palette.teal),
            .init(id: "up", title: "Upload", value: "1.1 MB/s", color: Palette.blue),
        ])
        snapshot(tooltip.frame(width: 170), width: 190, height: 90, name: "tooltip")
    }

    @Test func sparklineFillsItsFrame() {
        snapshot(
            Sparkline(values: [0.1, 0.4, 0.2, 0.8, 0.5], domain: 0 ... 1, color: Palette.blue)
                .frame(width: 120, height: 32),
            width: 120,
            height: 32,
            name: "sparkline"
        )
    }

    // MARK: Axes

    /// A minute of readings every 2 s, ending at the last one.
    private func minute(_ middle: Double, _ swing: Double) -> [History<Double>.Point] {
        points((0 ..< 30).map { middle + swing * sin(Double($0) / 3) })
    }

    private var newest: Date {
        Date(timeIntervalSince1970: 1_800_000_000 + 29 * 2)
    }

    private func cpuChart(hover: Date? = nil) -> some View {
        InteractiveChart(
            series: [ChartSeries(
                id: "cpu", title: "CPU", color: Palette.blue, points: minute(0.35, 0.2),
                axisFormat: { Format.percent($0) }, format: { Format.percent($0, style: .precise) }
            )],
            domain: 0 ... 1,
            height: 104,
            initialHover: hover,
            axes: .lastMinute
        )
        .frame(width: 300)
        .padding(12)
    }

    private func networkChart(hover: Date? = nil) -> some View {
        InteractiveChart(
            series: [
                ChartSeries(
                    id: "down", title: "Download", color: Palette.teal, points: minute(2e6, 1.5e6),
                    axisFormat: { "↓ \(Format.rate($0))" }, format: { Format.rate($0, style: .precise) }
                ),
                ChartSeries(
                    id: "up", title: "Upload", color: Palette.blue, points: minute(0.4e6, 0.3e6),
                    axisFormat: { "↑ \(Format.rate($0))" }, format: { Format.rate($0, style: .precise) }
                ),
            ],
            mirrored: true,
            height: 104,
            initialHover: hover,
            axes: .lastMinute
        )
        .frame(width: 300)
        .padding(12)
    }

    @Test(arguments: [true, false])
    func axesLabelValuesAndTime(dark: Bool) {
        snapshotPanel(cpuChart(), name: "axes", dark: dark)
    }

    @Test(arguments: [true, false])
    func axesKeepTheHoverReadout(dark: Bool) {
        snapshotPanel(cpuChart(hover: newest.addingTimeInterval(-30)), name: "axes-hover", dark: dark)
    }

    @Test(arguments: [true, false])
    func mirroredAxesLabelEachHalf(dark: Bool) {
        snapshotPanel(networkChart(hover: newest.addingTimeInterval(-20)), name: "axes-mirrored", dark: dark)
    }

    @Test(arguments: [true, false])
    func valueAxisAloneInAPanel(dark: Bool) {
        let chart = InteractiveChart(
            series: [ChartSeries(
                id: "gpu", title: "GPU", color: Palette.purple, points: minute(0.5, 0.3),
                axisFormat: { Format.percent($0) }, format: { Format.percent($0, style: .precise) }
            )],
            domain: 0 ... 1,
            height: 56,
            axes: .values
        )
        snapshotPanel(chart.frame(width: 280).padding(12), name: "axes-values", dark: dark)
    }

    @Test func timeLabelsCountBackFromNow() {
        #expect(ChartAxes.agoText(0) == "now")
        #expect(ChartAxes.agoText(30) == "30 s")
        #expect(ChartAxes.agoText(60) == "60 s")
        #expect(ChartAxes.agoText(600) == "10 min")
        #expect(ChartAxes.agoText(86400) == "24 h")
    }

    @Test func mirroredValueLabelsGiveEachHalfItsOwnPeak() {
        let layout = ChartAxisLayout(
            axes: .lastMinute,
            series: [
                ChartSeries(id: "down", title: "", color: .blue, points: points([1000, 4000]), format: { "↓\($0)" }),
                ChartSeries(id: "up", title: "", color: .blue, points: points([500, 100]), format: { "↑\($0)" }),
            ],
            mirrored: true,
            sharedScale: false
        )
        #expect(layout.valueLabel(1) == "↓4000.0")
        #expect(layout.valueLabel(-1) == "↑500.0")
        #expect(layout.valueLabel(0) == nil)
        #expect(layout.timeMarks.count == 3)
        #expect(layout.timeDomain?.upperBound == layout.newest)
    }

    @Test func seriesSnapToTheNearestPoint() {
        let series = ChartSeries(id: "cpu", title: "CPU", color: .blue, points: points([1, 2, 3])) { "\($0)" }
        let date = Date(timeIntervalSince1970: 1_800_000_002.9)
        #expect(series.nearest(to: date)?.value == 2)
    }
}
