import Charts
import GlassWorkCore
import SwiftUI

/// Value labels with light grid lines beside a chart, and time labels under it.
///
/// Off by default: sparklines and small charts have no room for them.
public struct ChartAxes: Equatable, Sendable {
    /// Seconds before the newest point where time labels stand: 60, 30 and 0 read "60 s", "30 s" and "now".
    /// Empty leaves the chart without a time axis.
    public var secondsAgo: [TimeInterval]
    /// Roughly how many value labels, picked at round numbers. Zero leaves the chart without a value axis.
    public var valueCount: Int

    public init(secondsAgo: [TimeInterval] = [], valueCount: Int = 3) {
        self.secondsAgo = secondsAgo
        self.valueCount = valueCount
    }

    public static let none = ChartAxes(valueCount: 0)
    /// Values only, for a chart that already has its time range written under it.
    public static let values = ChartAxes()
    /// Values, and time labels across the last minute.
    public static let lastMinute = ChartAxes(secondsAgo: [60, 30, 0])

    var showsTime: Bool {
        !secondsAgo.isEmpty
    }

    var showsValues: Bool {
        valueCount > 0
    }

    /// `60 s`, `5 min`, `2 h`, or `now` for the newest point.
    static func agoText(_ seconds: TimeInterval) -> String {
        let whole = Int(seconds.rounded())
        return switch whole {
        case ...0: loc("now")
        case ..<120: loc("\(whole) s")
        case ..<7200: loc("\(whole / 60) min")
        default: loc("\(whole / 3600) h")
        }
    }
}

/// Where the axis marks of one chart stand and what they say. Kept apart from the chart, which only places them.
struct ChartAxisLayout {
    let axes: ChartAxes
    let series: [ChartSeries]
    let mirrored: Bool
    let sharedScale: Bool

    private static let font = Font.system(size: 9)
    private static let grid = StrokeStyle(lineWidth: 0.5)

    /// The newest moment drawn, which the time labels count back from.
    var newest: Date? {
        series.compactMap(\.points.last?.date).max()
    }

    /// The last minute stays the width of the chart even while it fills up after launch.
    var timeDomain: ClosedRange<Date>? {
        guard axes.showsTime, let newest, let span = axes.secondsAgo.max(), span > 0 else { return nil }
        let oldest = series.compactMap(\.points.first?.date).min() ?? newest
        return min(oldest, newest.addingTimeInterval(-span)) ... newest
    }

    /// The largest value of a mirrored series, which its half of the chart is scaled to.
    static func peak(of index: Int, in series: [ChartSeries], sharedScale: Bool) -> Double {
        let points = sharedScale ? series.flatMap(\.points) : series[index].points
        return max(points.map(\.value).max() ?? 1, 0.000_1)
    }

    /// What a value label says. A mirrored chart is drawn from -1 to 1, so its labels give each half's own peak
    /// in that series' unit, and the line between the halves goes without one.
    func valueLabel(_ plotted: Double) -> String? {
        guard let first = series.first else { return nil }
        guard mirrored else {
            return (first.axisFormat ?? first.format)(plotted)
        }
        guard plotted != 0 else { return nil }
        let index = plotted > 0 ? 0 : min(1, series.count - 1)
        let line = series[index]
        let value = abs(plotted) * Self.peak(of: index, in: series, sharedScale: sharedScale)
        return (line.axisFormat ?? line.format)(value)
    }

    /// A mirrored chart marks the top of each half and the line between them; others pick round numbers.
    @AxisContentBuilder
    var valueAxis: some AxisContent {
        if mirrored {
            AxisMarks(position: .trailing, values: [-1.0, 0, 1] as [Double]) { value in
                valueMark(value)
            }
        } else {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: axes.valueCount)) { value in
                valueMark(value)
            }
        }
    }

    @AxisMarkBuilder
    private func valueMark(_ value: AxisValue) -> some AxisMark {
        AxisGridLine(stroke: Self.grid)
            .foregroundStyle(.primary.opacity(0.16))
        AxisValueLabel {
            if let plotted = value.as(Double.self), let text = valueLabel(plotted) {
                Text(text).font(Self.font).monospacedDigit().foregroundStyle(Color.primary.opacity(0.60))
            }
        }
    }

    var timeMarks: [Date] {
        guard let newest else { return [] }
        return axes.secondsAgo.sorted(by: >).map { newest.addingTimeInterval(-$0) }
    }

    /// The oldest label hangs right of its line and the newest left of it, so neither leaves the chart.
    var timeAxis: some AxisContent {
        AxisMarks(values: timeMarks) { value in
            AxisGridLine(stroke: Self.grid)
                .foregroundStyle(.primary.opacity(0.1))
            AxisValueLabel(anchor: anchor(value), collisionResolution: .disabled) {
                if let date = value.as(Date.self), let newest {
                    Text(ChartAxes.agoText(newest.timeIntervalSince(date)))
                        .font(Self.font)
                        .foregroundStyle(Color.primary.opacity(0.60))
                }
            }
        }
    }

    private func anchor(_ value: AxisValue) -> UnitPoint {
        if value.index == 0, value.count > 1 {
            return .topLeading
        }
        return value.index == value.count - 1 ? .topTrailing : .top
    }
}
