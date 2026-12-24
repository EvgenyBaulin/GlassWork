import Charts
import GlassWorkCore
import SwiftUI
import WidgetKit

/// How a chart draws its values. Bars with a `unit` fill that span of time; others get a fixed width.
public enum ChartStyle: Equatable, Sendable {
    case area
    case bars(unit: Calendar.Component? = nil, width: CGFloat = 3)
    /// Series pile up on each other, so the height of a bar is their sum.
    case stackedBars(unit: Calendar.Component)
    /// Series stand side by side, for comparing two periods.
    case groupedBars(unit: Calendar.Component)

    fileprivate var unit: Calendar.Component? {
        switch self {
        case .area: nil
        case let .bars(unit, _): unit
        case let .stackedBars(unit), let .groupedBars(unit): unit
        }
    }
}

/// One line of a chart.
public struct ChartSeries: Identifiable {
    public let id: String
    public let title: String
    public let color: Color
    public let points: [History<Double>.Point]
    public let format: (Double) -> String
    /// Shorter text for the value axis, such as `50%` where the readout says `50.0%`. Nil uses `format`.
    public let axisFormat: ((Double) -> String)?
    /// False for a value shown only in the hover readout, such as Ping's loss next to its latency.
    public let isPlotted: Bool

    public init(
        id: String,
        title: String,
        color: Color,
        points: [History<Double>.Point],
        isPlotted: Bool = true,
        axisFormat: ((Double) -> String)? = nil,
        format: @escaping (Double) -> String
    ) {
        self.id = id
        self.title = title
        self.color = color
        self.points = points
        self.isPlotted = isPlotted
        self.axisFormat = axisFormat
        self.format = format
    }

    /// The point closest to a moment, used to snap the hover readout.
    public func nearest(to date: Date) -> History<Double>.Point? {
        points.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
    }
}

/// Area chart that shows the value under the cursor and returns to normal when it leaves.
///
/// With two series and `mirrored`, the second one grows downwards on its own scale.
public struct InteractiveChart: View {
    private let series: [ChartSeries]
    private let domain: ClosedRange<Double>?
    private let mirrored: Bool
    private let height: CGFloat
    private let tooltipDate: Date.FormatStyle
    private let style: ChartStyle
    private let reference: Double?
    private let emphasized: Date?
    private let showsTotal: Bool
    private let sharedScale: Bool
    private let areaOpacity: Double
    private let lineWidth: CGFloat?
    private let axes: ChartAxes
    private let showsZeroTrack: Bool
    @State private var hover: Date?
    /// The segment of a stacked bar under the cursor.
    @State private var hoverSeries: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// `reference` draws a dashed line at that value, such as an average.
    /// `emphasized` keeps one bar in full color and tones down the rest, for today among other days.
    /// `sharedScale` draws a mirrored pair on one scale, so a small series stays small next to a large one.
    /// `initialHover` starts the chart as if the cursor were there, for tests of the hover state, and
    /// `initialHoverSeries` picks the segment of a stacked bar. `showsTotal` puts the sum of a stacked bar in the
    /// tooltip's heading. `areaOpacity` is how much of a series' colour fills its area, and a nil `lineWidth` leaves
    /// the area without a line on top. `axes` adds value and time labels, for charts with room for them.
    /// `showsZeroTrack` draws a faint 2 pt stub where a bar is zero, so an empty span of time still reads as one.
    public init(
        series: [ChartSeries],
        domain: ClosedRange<Double>? = nil,
        mirrored: Bool = false,
        height: CGFloat = 76,
        tooltipDate: Date.FormatStyle = Date.FormatStyle(date: .omitted, time: .standard).regional,
        style: ChartStyle = .area,
        reference: Double? = nil,
        emphasized: Date? = nil,
        showsTotal: Bool = false,
        sharedScale: Bool = false,
        initialHover: Date? = nil,
        initialHoverSeries: String? = nil,
        areaOpacity: Double = 0.28,
        lineWidth: CGFloat? = 1.5,
        axes: ChartAxes = .none,
        showsZeroTrack: Bool = false
    ) {
        self.series = series
        self.domain = domain
        self.mirrored = mirrored
        self.height = height
        self.tooltipDate = tooltipDate
        self.style = style
        self.reference = reference
        self.emphasized = emphasized
        self.showsTotal = showsTotal
        self.sharedScale = sharedScale
        self.areaOpacity = areaOpacity
        self.lineWidth = lineWidth
        self.axes = axes
        self.showsZeroTrack = showsZeroTrack
        _hover = State(initialValue: initialHover)
        _hoverSeries = State(initialValue: initialHoverSeries)
    }

    public var body: some View {
        scaled
            .chartXAxis { axisLayout.timeAxis }
            .chartXAxis(axes.showsTime ? .visible : .hidden)
            .chartYAxis { axisLayout.valueAxis }
            .chartYAxis(axes.showsValues ? .visible : .hidden)
            .chartLegend(.hidden)
            .chartYScale(domain: yDomain)
            .chartOverlay { proxy in
                GeometryReader { geometry in
                    hoverLayer(proxy: proxy, geometry: geometry)
                }
            }
            .frame(height: height)
            .animation(HoverMotion.animation(reduceMotion: reduceMotion), value: hover == nil)
            .widgetAccentable()
    }

    private var plottedSeries: [ChartSeries] {
        series.filter(\.isPlotted)
    }

    private var axisLayout: ChartAxisLayout {
        ChartAxisLayout(axes: axes, series: plottedSeries, mirrored: mirrored, sharedScale: sharedScale)
    }

    /// A time axis holds the chart to its span, so the labels stay put while the history fills up.
    @ViewBuilder
    private var scaled: some View {
        if style == .area, let domain = axisLayout.timeDomain {
            chart.chartXScale(domain: domain)
        } else {
            chart
        }
    }

    private var chart: some View {
        Chart {
            ForEach(Array(plottedSeries.enumerated()), id: \.element.id) { index, line in
                ForEach(line.points, id: \.date) { point in
                    if style == .area {
                        areaMarks(point, line: line, index: index)
                    } else {
                        barMark(point, line: line, index: index)
                    }
                }
            }
            if let reference {
                RuleMark(y: .value("Reference", reference))
                    .foregroundStyle(Palette.orange)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
            if let hover, style == .area {
                RuleMark(x: .value("Cursor", hover))
                    .foregroundStyle(.primary.opacity(0.5))
                    .lineStyle(StrokeStyle(lineWidth: 1))
                ForEach(Array(plottedSeries.enumerated()), id: \.element.id) { index, line in
                    if let point = line.nearest(to: hover) {
                        PointMark(
                            x: .value("Time", point.date),
                            y: .value("Value", plotted(point.value, index: index))
                        )
                        .foregroundStyle(line.color)
                        .symbolSize(36)
                    }
                }
            }
        }
    }

    @ChartContentBuilder
    private func areaMarks(_ point: History<Double>.Point, line: ChartSeries, index: Int) -> some ChartContent {
        AreaMark(
            x: .value("Time", point.date),
            yStart: .value("Base", mirrored ? 0 : yDomain.lowerBound),
            yEnd: .value("Value", plotted(point.value, index: index)),
            series: .value("Series", line.id)
        )
        // The cursor tones the areas down to a little over half, so the crosshair and dots stand out.
        .foregroundStyle(line.color.opacity(hover == nil ? areaOpacity : areaOpacity * 4 / 7))
        if let lineWidth {
            LineMark(
                x: .value("Time", point.date),
                y: .value("Value", plotted(point.value, index: index)),
                series: .value("Series", line.id)
            )
            .foregroundStyle(line.color)
            .lineStyle(StrokeStyle(lineWidth: lineWidth, lineJoin: .round))
        }
    }

    /// The bar under the cursor stays bright while the others step back.
    @ChartContentBuilder
    private func barMark(_ point: History<Double>.Point, line: ChartSeries, index: Int) -> some ChartContent {
        let color = line.color.opacity(barOpacity(at: point.date, in: line))
        if case .stackedBars = style {
            BarMark(
                x: .value("Time", point.date, unit: style.unit ?? .day),
                y: .value("Value", point.value),
                width: .ratio(0.7)
            )
            .foregroundStyle(color)
        } else if case let .groupedBars(unit) = style {
            BarMark(
                x: .value("Time", point.date, unit: unit),
                y: .value("Value", point.value),
                width: .ratio(0.8)
            )
            .position(by: .value("Series", line.id))
            .foregroundStyle(color)
            .cornerRadius(2)
        } else if let unit = style.unit {
            let isTrack = showsZeroTrack && point.value == 0
            BarMark(
                x: .value("Time", point.date, unit: unit),
                yStart: .value("Base", 0),
                yEnd: .value(
                    "Value",
                    isTrack ? yDomain.upperBound * 2 / height : plotted(point.value, index: index)
                ),
                width: .ratio(0.7)
            )
            .foregroundStyle(isTrack ? line.color.opacity(0.25) : color)
            .cornerRadius(2)
        } else {
            BarMark(
                x: .value("Time", point.date),
                yStart: .value("Base", 0),
                yEnd: .value("Value", plotted(point.value, index: index)),
                width: .fixed(barWidth)
            )
            .foregroundStyle(color)
            .cornerRadius(1)
        }
    }

    private func barOpacity(at date: Date, in line: ChartSeries) -> Double {
        if let hover {
            guard hover == date else { return 0.35 }
            return hoverSeries == nil || hoverSeries == line.id ? 1 : 0.5
        }
        if let emphasized {
            return emphasized == date ? 1 : 0.55
        }
        return 1
    }

    private var barWidth: CGFloat {
        if case let .bars(_, width) = style {
            return width
        }
        return 3
    }

    private var yDomain: ClosedRange<Double> {
        if mirrored {
            return -1.05 ... 1.05
        }
        if let domain {
            return domain
        }
        if case .stackedBars = style {
            let sums = Dictionary(plottedSeries.flatMap(\.points).map { ($0.date, $0.value) }, uniquingKeysWith: +)
            return 0 ... max((sums.values.max() ?? 1) * 1.05, 0.000_1)
        }
        return 0 ... max((plottedSeries.flatMap(\.points).map(\.value).max() ?? 1) * 1.1, 0.000_1)
    }

    /// Mirrored series are normalized separately, otherwise the smaller one lies flat on the axis; `sharedScale`
    /// keeps one scale for both.
    private func plotted(_ value: Double, index: Int) -> Double {
        guard mirrored else { return value }
        let peak = ChartAxisLayout.peak(of: index, in: plottedSeries, sharedScale: sharedScale)
        return value / peak * (index == 0 ? 1 : -1)
    }

    /// Axes take room around the plot, so the cursor and the tooltip are measured from where the plot starts.
    private func hoverLayer(proxy: ChartProxy, geometry: GeometryProxy) -> some View {
        let plot = proxy.plotFrame.map { geometry[$0] } ?? CGRect(origin: .zero, size: geometry.size)
        return ZStack(alignment: .topLeading) {
            Rectangle()
                .fill(.clear)
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case let .active(location):
                        hover = snapped(proxy.value(atX: location.x - plot.minX, as: Date.self))
                        hoverSeries = segment(atY: proxy.value(atY: location.y - plot.minY, as: Double.self))
                    case .ended:
                        hover = nil
                        hoverSeries = nil
                    }
                }
            if let hover, let frame = segmentFrame(at: hover, proxy: proxy, size: plot.size) {
                RoundedRectangle(cornerRadius: 2)
                    .strokeBorder(.white, lineWidth: 1.5)
                    .frame(width: frame.width, height: frame.height)
                    .offset(x: plot.minX + frame.minX, y: plot.minY + frame.minY)
                    .allowsHitTesting(false)
            }
            if let hover, let position = proxy.position(forX: hover) {
                ChartTooltip(
                    date: hover,
                    rows: tooltipRows(at: hover),
                    dateStyle: tooltipDate,
                    total: total(at: hover),
                    heading: hover == emphasized ? loc("Today") : nil
                )
                .fixedSize()
                .alignmentGuide(.leading) { size in
                    -tooltipX(plot.minX + position, width: size.width, container: geometry.size.width)
                }
                .offset(y: height < Self.tallEnoughForTooltip ? height + 4 : 0)
                .allowsHitTesting(false)
            }
        }
    }

    /// Below this the tooltip would sit on the cursor, so it goes under the chart instead.
    private static let tallEnoughForTooltip: CGFloat = 50

    private func snapped(_ date: Date?) -> Date? {
        guard let date else { return nil }
        return series.first?.nearest(to: date)?.date
    }

    private func tooltipRows(at date: Date) -> [ChartTooltip.Row] {
        series.compactMap { line in
            line.nearest(to: date).map {
                ChartTooltip.Row(
                    id: line.id,
                    title: line.title,
                    value: line.format($0.value),
                    color: line.color,
                    isDimmed: hoverSeries != nil && hoverSeries != line.id
                )
            }
        }
    }

    private var isStacked: Bool {
        if case .stackedBars = style {
            return true
        }
        return false
    }

    /// The stacked series a value on the vertical axis falls in, nil above the bar or when nothing is stacked.
    private func segment(atY value: Double?) -> String? {
        guard isStacked, let value, let hover, value >= 0 else { return nil }
        var base = 0.0
        for line in plottedSeries {
            let top = base + (line.nearest(to: hover)?.value ?? 0)
            if value < top {
                return line.id
            }
            base = top
        }
        return nil
    }

    /// Where the hovered segment lies, for its outline.
    private func segmentFrame(at date: Date, proxy: ChartProxy, size: CGSize) -> CGRect? {
        guard isStacked, let id = hoverSeries, let start = proxy.position(forX: date) else { return nil }
        var base = 0.0
        for line in plottedSeries {
            let top = base + (line.nearest(to: date)?.value ?? 0)
            if line.id == id, top > base,
               let upper = proxy.position(forY: top), let lower = proxy.position(forY: base)
            {
                // A day's position is where its slot begins; the bar is 70% wide in the middle of it.
                let slot = size.width / CGFloat(max(series.first?.points.count ?? 1, 1))
                return CGRect(x: start + slot * 0.15, y: upper, width: slot * 0.7, height: lower - upper)
            }
            base = top
        }
        return nil
    }

    private func total(at date: Date) -> String? {
        guard showsTotal, isStacked, let format = series.first?.format else { return nil }
        return format(series.compactMap { $0.nearest(to: date)?.value }.reduce(0, +))
    }

    /// 16 pt right of the cursor, flipping left near the edge and staying 8 pt inside the chart.
    private func tooltipX(_ cursor: CGFloat, width: CGFloat, container: CGFloat) -> CGFloat {
        TooltipPlacement.x(cursor, width: width, container: container)
    }
}

/// Dense glass readout: plain glass is unreadable over a chart.
struct ChartTooltip: View {
    struct Row: Identifiable {
        let id: String
        let title: String
        let value: String
        let color: Color
        /// Steps back while another row is the one under the cursor.
        var isDimmed = false
    }

    var date: Date?
    let rows: [Row]
    var dateStyle = Date.FormatStyle(date: .omitted, time: .standard).regional
    /// The sum of stacked rows. It moves the date to the top, where the sum follows it.
    var total: String?
    /// Stands in for the date in the heading, such as `Today`.
    var heading: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            if let date, let total {
                Text("\(heading ?? date.formatted(dateStyle)) · \(total)")
                    .foregroundStyle(Color.primary.opacity(0.60))
                    .monospacedDigit()
            }
            ForEach(rows) { row in
                HStack(spacing: 5) {
                    Circle().fill(row.color).frame(width: 6, height: 6)
                    Text(row.title).foregroundStyle(Color.primary.opacity(0.60))
                    Spacer(minLength: 8)
                    Text(row.value).fontWeight(.semibold).monospacedDigit()
                }
                .opacity(row.isDimmed ? 0.5 : 1)
            }
            if let date, total == nil {
                Text(date.formatted(dateStyle))
                    .foregroundStyle(Color.primary.opacity(0.60))
                    .monospacedDigit()
            }
        }
        .font(.system(size: 11))
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(.regularMaterial, in: .rect(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(.white.opacity(0.12)))
    }
}

/// Small line used in the menu bar and in tiles.
public struct Sparkline: View {
    private let values: [Double]
    private let domain: ClosedRange<Double>?
    private let color: Color
    private let filled: Bool

    public init(values: [Double], domain: ClosedRange<Double>? = nil, color: Color = .primary, filled: Bool = true) {
        self.values = values
        self.domain = domain
        self.color = color
        self.filled = filled
    }

    public var body: some View {
        Canvas { context, size in
            guard values.count > 1 else { return }
            let upper = domain?.upperBound ?? max(values.max() ?? 1, 0.000_1)
            let lower = domain?.lowerBound ?? 0
            let step = size.width / CGFloat(values.count - 1)
            var line = Path()
            for (index, value) in values.enumerated() {
                let share = (value - lower) / max(upper - lower, 0.000_1)
                let point = CGPoint(x: CGFloat(index) * step, y: size.height * (1 - min(max(share, 0), 1)))
                if index == 0 {
                    line.move(to: point)
                } else {
                    line.addLine(to: point)
                }
            }
            if filled {
                var area = line
                area.addLine(to: CGPoint(x: size.width, y: size.height))
                area.addLine(to: CGPoint(x: 0, y: size.height))
                area.closeSubpath()
                context.fill(area, with: .color(color.opacity(0.3)))
            }
            context.stroke(line, with: .color(color), lineWidth: 1)
        }
    }
}

/// Thin progress bar. With a `readout`, hovering it shows the shared tooltip with those rows.
public struct ThinBar: View {
    private let value: Double
    private let tint: Color
    private let height: CGFloat
    private let readout: [HoverRow]
    private let initialHover: CGPoint?
    @State private var isHovered: Bool

    public init(
        value: Double,
        tint: Color,
        height: CGFloat = 4,
        readout: [HoverRow] = [],
        initialHover: CGPoint? = nil
    ) {
        self.value = min(max(value, 0), 1)
        self.tint = tint
        self.height = height
        self.readout = readout
        self.initialHover = initialHover
        _isHovered = State(initialValue: initialHover != nil)
    }

    public var body: some View {
        if readout.isEmpty {
            bar
        } else {
            bar
                .overlay {
                    if isHovered {
                        Capsule().strokeBorder(Color.primary.opacity(0.60), lineWidth: 1)
                    }
                }
                .hoverReadout(initialHover: initialHover, onHoverChanged: { point, _ in
                    isHovered = point != nil
                }) { _, _ in readout.map(\.tooltipRow) }
        }
    }

    private var bar: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule()
                    .fill(tint)
                    .frame(width: max(geometry.size.width * value, value > 0 ? height : 0))
                    .widgetAccentable()
            }
        }
        .frame(height: height)
    }
}
