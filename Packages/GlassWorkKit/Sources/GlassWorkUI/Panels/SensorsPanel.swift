import GlassWorkCore
import SwiftUI

public extension SensorGroup {
    var title: String {
        switch self {
        case .cpuPerformance: loc("CPU: fast cores")
        case .cpuEfficiency: loc("CPU: efficient cores")
        case .gpu: loc("GPU")
        case .soc: loc("SoC and memory")
        case .battery: loc("Battery")
        case .storage: loc("SSD")
        case .power: loc("Power")
        case .ambient: loc("Ambient")
        case .other: loc("Other")
        }
    }
}

/// Every sensor this Mac exposes, grouped, with a short history and the session minimum and maximum.
struct SensorsPanel: View {
    let monitor: SystemMonitor
    @AppStorage(PanelRange.sensors) private var range = TieredHistory.Range.hour
    @Environment(\.panelActions) private var actions

    private var options: [String: String] {
        actions.moduleOptions(.sensors)
    }

    var body: some View {
        SensorsPanelContent(
            sample: monitor.sensors,
            tracker: monitor.sensorTracks,
            groups: SensorGroupOptions(options: options).shownGroups,
            showsKeys: options.flag(ItemOption.showsSensorKeys, default: true),
            display: HardwareDisplayOptions(options: options),
            range: range,
            setRange: { range = $0 }
        )
    }
}

extension TemperatureZone {
    var title: String {
        switch self {
        case .cool: loc("Cool")
        case .warm: loc("Warm")
        case .hot: loc("Too hot")
        }
    }
}

struct SensorsPanelContent: View {
    let sample: SensorSample?
    let tracker: SensorTracker
    let groups: [SensorGroup]
    /// Off, rows read "Sensor 1, 2…" within their group instead of the raw SMC key.
    var showsKeys = true
    var display = HardwareDisplayOptions()
    /// Starts a sparkline as if the cursor were on its newest point, for tests of the hover state.
    var hoveredKey: String?
    /// Starts an average tile (by its title) as if the cursor were on it, for tests of the hover state.
    var hoveredAverage: String?
    /// The span of the sparklines. The caller keeps it, so the panel opens on the range it was left on.
    var range = TieredHistory.Range.hour
    var setRange: (TieredHistory.Range) -> Void = { _ in }
    var now = Date()
    @State private var query = ""

    var body: some View {
        PanelFrame(
            module: .sensors,
            // "0 sensors" above "no sensors" would say it twice.
            subtitle: sample?.readings.isEmpty == false
                ? loc("\(sample?.readings.count ?? 0) sensors") + " · " + SensorText.unitSymbol : "",
            footerTitle: sample?.readings.isEmpty == false ? loc("Copy all") : nil,
            footerAction: sample.map { sample in { copy(sample) } }
        ) {
            if let sample, !sample.readings.isEmpty {
                searchField
                averages(sample)
                if display.showsHistory, display.period == nil { RangePicker(range: Binding(
                    get: { range },
                    set: setRange
                )) }
                VStack(alignment: .leading, spacing: 0) {
                    columnHeader.frame(height: 20, alignment: .top)
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(groups, id: \.self) { group in
                                section(group, readings: filtered(sample, group))
                            }
                        }
                    }
                    .frame(maxHeight: 340)
                }
                Text(loc("Min/max since launch"))
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
            } else {
                Text(loc("No sensors available on this Mac"))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 80)
            }
        }
    }

    /// The design's search field: 28 pt tall, white 8%, radius 10, a 14 pt glyph at 55%.
    private var searchField: some View {
        HStack(spacing: 6) {
            Image("ClipboardSearch", bundle: .module)
                .renderingMode(.template)
                .resizable()
                .frame(width: 10.5, height: 10.5)
                .padding(1.75)
                .frame(width: 14, height: 14)
                .opacity(0.55)
            TextField(
                "",
                text: $query,
                prompt: Text(loc("Search sensors")).font(.system(size: 12)).foregroundStyle(.tertiary)
            )
            .textFieldStyle(.plain)
            .font(.system(size: 12))
        }
        .padding(.horizontal, 8)
        .frame(height: 28)
        .background(SetupStyle.field, in: .rect(cornerRadius: 10))
    }

    private func averages(_ sample: SensorSample) -> some View {
        let tiles: [AverageTile] = [
            .init(loc("avg CPU"), sample.averageCPU, Palette.blue, [.cpuPerformance, .cpuEfficiency]),
            .init(loc("avg GPU"), sample.averageGPU, Palette.purple, [.gpu]),
            .init(loc("avg SoC"), sample.averageSoC, Palette.green, [.soc]),
            .init(loc("avg SSD"), sample.average(of: [.storage]), Palette.cyan, [.storage]),
        ]
        return HStack(spacing: Self.tileGap) {
            ForEach(tiles, id: \.title, content: average)
        }
        // One hover area for the whole row: the tooltip is wider than a tile, and placed over the row it stays
        // inside the panel. Over the tile alone it would hang past the panel's edge.
        .hoverReadout(
            initialHover: tiles.firstIndex { $0.title == hoveredAverage }.map { CGPoint(x: 8 + $0 * 80, y: 8) }
        ) { point, size in
            let step = (size.width + Self.tileGap) / CGFloat(tiles.count)
            let index = min(max(Int(point.x / step), 0), tiles.count - 1)
            return rows(of: tiles[index], in: sample)
        }
    }

    private static let tileGap: CGFloat = 8

    private struct AverageTile {
        let title: String
        let value: Double?
        let tint: Color
        let groups: [SensorGroup]

        init(_ title: String, _ value: Double?, _ tint: Color, _ groups: [SensorGroup]) {
            self.title = title
            self.value = value
            self.tint = tint
            self.groups = groups
        }
    }

    private func rows(of tile: AverageTile, in sample: SensorSample) -> [ChartTooltip.Row] {
        let members = sample.readings.filter { tile.groups.contains($0.group) }
        return TemperatureHover.rows(
            celsius: tile.value,
            hottest: members.map(\.celsius).max(),
            peak: members.compactMap { tracker.track(for: $0.key)?.maximum }.max()
        ).map(\.tooltipRow)
    }

    /// A chip 46 pt tall: the title at 10 pt in the group's colour, the value below it at 18 pt.
    private func average(_ tile: AverageTile) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(tile.title).font(.system(size: 10, weight: .semibold)).foregroundStyle(tile.tint.asText).lineLimit(1)
            Text(tile.value.map { SensorText.degrees($0) } ?? "—")
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .monospacedDigit()
        }
        .padding(.top, 6)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, minHeight: 46, maxHeight: 46, alignment: .topLeading)
        .background(Color.primary.opacity(0.06), in: .rect(cornerRadius: 10))
    }

    private var columnHeader: some View {
        SensorColumns(
            name: Text(loc("SENSOR")),
            now: Text(loc("NOW")),
            minimum: Text(loc("MIN")),
            maximum: Text(loc("MAX")),
            trailing: Text(rangeTitle).frame(maxWidth: .infinity, alignment: .leading)
        )
        .font(.system(size: 9, weight: .semibold))
        .foregroundStyle(.tertiary)
    }

    private var rangeTitle: String {
        if let period = display.period { return loc("Last \(Int(period / 60)) min") }
        return switch range {
        case .minute: loc("1 MIN")
        case .hour: loc("1 H")
        case .day: loc("24 H")
        }
    }

    private func filtered(_ sample: SensorSample, _ group: SensorGroup) -> [SensorReading] {
        sample.readings.filter { reading in
            reading.group == group && (query.isEmpty
                || reading.key.localizedCaseInsensitiveContains(query)
                || group.title.localizedCaseInsensitiveContains(query))
        }
    }

    /// A divider, the group in capitals with its average in the group's colour, then a row every 22 pt.
    @ViewBuilder
    private func section(_ group: SensorGroup, readings: [SensorReading]) -> some View {
        if !readings.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Divider()
                HStack(alignment: .firstTextBaseline) {
                    Text(group.title.uppercased()).font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    let values = readings.map(\.celsius)
                    Text(loc("avg \(SensorText.degrees(values.reduce(0, +) / Double(values.count)))"))
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(group.tint.asText)
                }
                .padding(.top, 6)
                .frame(height: 26, alignment: .top)
                KeyboardNavigationRows(Array(readings.enumerated()), id: \.element.id) { offset, reading in
                    row(reading, title: showsKeys ? reading.key : loc("Sensor \(offset + 1)"), tint: group.tint)
                        .frame(height: 22, alignment: .top)
                }
                Spacer(minLength: 0).frame(height: 8)
            }
        }
    }

    private func row(_ reading: SensorReading, title: String, tint: Color) -> some View {
        SensorRow(
            reading: reading,
            title: title,
            isKey: showsKeys,
            tint: tint,
            points: display.history(
                tracker.track(for: reading.key)?.points(in: display.period == nil ? range : .hour, now: now),
                at: now
            ) ?? [],
            track: tracker.track(for: reading.key),
            hovered: hoveredKey == reading.key
        )
    }

    private func copy(_ sample: SensorSample) {
        let text = sample.readings.map { "\($0.key)\t\(String(format: "%.1f", $0.celsius))" }.joined(separator: "\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

/// The columns of the sensor table: the name, then the current value ending 94 pt before the sparkline's edge, the
/// minimum and maximum, and the 52 pt sparkline.
private struct SensorColumns<Name: View, Now: View, Minimum: View, Maximum: View, Trailing: View>: View {
    let name: Name
    let now: Now
    let minimum: Minimum
    let maximum: Maximum
    let trailing: Trailing

    var body: some View {
        HStack(spacing: 0) {
            name.frame(maxWidth: .infinity, alignment: .leading)
            now.frame(width: 50, alignment: .trailing)
            minimum.frame(width: 42, alignment: .trailing)
            maximum.frame(width: 40, alignment: .trailing)
            trailing.frame(width: 52).padding(.leading, 12)
        }
        .lineLimit(1)
    }
}

extension SensorGroup {
    /// The colour of a group's average and sparklines.
    var tint: Color {
        switch self {
        case .cpuPerformance, .cpuEfficiency: Palette.blue
        case .gpu: Palette.purple
        case .soc, .battery: Palette.green
        case .storage: Palette.cyan
        case .power: Palette.yellow
        case .ambient: Palette.teal
        case .other: Palette.gray
        }
    }
}

/// Temperatures without the letter, since the panel's subtitle names the unit.
enum SensorText {
    private static var isFahrenheit: Bool {
        switch Format.temperatureUnit {
        case .fahrenheit: true
        case .celsius: false
        case .system: Locale.current.measurementSystem == .us
        }
    }

    static var unitSymbol: String {
        isFahrenheit ? "°F" : "°C"
    }

    /// "54.2°" with one decimal, "41°" with none.
    static func degrees(_ celsius: Double, decimals: Int = 0) -> String {
        let value = isFahrenheit ? celsius * 9 / 5 + 32 : celsius
        return String(format: "%.\(decimals)f°", value)
    }
}

/// One sensor: its name, the current value, the session minimum and maximum, and a sparkline of the range.
private struct SensorRow: View {
    let reading: SensorReading
    let title: String
    /// A raw SMC key is set in the monospaced face.
    let isKey: Bool
    let tint: Color
    /// The readings of the range the panel is on.
    let points: [History<Double>.Point]
    let track: SensorTrack?
    let hovered: Bool
    /// The row under the cursor goes above the next ones, so the sparkline's readout is not covered.
    @State private var isOver = false

    var body: some View {
        SensorColumns(
            name: Text(title).font(.system(size: 12, design: isKey ? .monospaced : .default)),
            now: Text(SensorText.degrees(reading.celsius, decimals: 1))
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .hoverReadout { _, _ in
                    TemperatureHover.rows(celsius: reading.celsius, hottest: nil, peak: track?.maximum)
                        .map(\.tooltipRow)
                },
            minimum: Text(track.map { SensorText.degrees($0.minimum) } ?? "—")
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary),
            maximum: Text(track.map { SensorText.degrees($0.maximum) } ?? "—")
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary),
            trailing: sparkline
        )
        .onHover { inside in if isOver != inside { isOver = inside } }
        .zIndex(isOver || hovered ? 1 : 0)
    }

    private var sparkline: some View {
        let values = points.map(\.value)
        // A flat sensor would fill the whole height, so the scale is at least four degrees wide.
        let low = (values.min() ?? 0)
        let peak = values.max() ?? 0
        let high = max(peak, low + 4)
        return InteractiveChart(
            series: [
                ChartSeries(
                    id: reading.key,
                    title: reading.key,
                    color: tint,
                    points: points,
                    format: Format.temperature
                ),
                // Only in the readout: which zone the temperature was in, and the highest one on the chart.
                ChartSeries(
                    id: "\(reading.key).zone",
                    title: loc("Zone"),
                    color: Palette.gray,
                    points: points,
                    isPlotted: false,
                    format: { TemperatureZone(celsius: $0).title }
                ),
                ChartSeries(
                    id: "\(reading.key).peak",
                    title: loc("Peak"),
                    color: Palette.red,
                    points: points.map { History<Double>.Point(date: $0.date, value: peak) },
                    isPlotted: false,
                    format: Format.temperature
                ),
            ],
            domain: (low - 1) ... (high + 1),
            height: 16,
            tooltipDate: Date.FormatStyle(date: .omitted, time: .standard).regional,
            initialHover: hovered ? points.last?.date : nil,
            areaOpacity: 0.16,
            lineWidth: 1.5
        )
    }
}

/// What the shared tooltip says about a current temperature: its zone and the highest value seen.
enum TemperatureHover {
    static func rows(celsius: Double?, hottest: Double?, peak: Double?) -> [HoverRow] {
        guard let celsius else { return [] }
        var rows = [HoverRow(title: loc("Zone"), value: TemperatureZone(celsius: celsius).title)]
        if let hottest {
            rows.append(HoverRow(title: loc("Hottest"), value: Format.temperature(hottest), color: Palette.orange))
        }
        if let peak {
            rows.append(HoverRow(title: loc("Peak"), value: Format.temperature(peak), color: Palette.red))
        }
        return rows
    }
}
