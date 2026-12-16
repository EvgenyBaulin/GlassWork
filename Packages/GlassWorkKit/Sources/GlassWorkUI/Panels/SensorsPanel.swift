import GlassWorkCore
import SwiftUI

public extension SensorGroup {
    var title: String {
        switch self {
        case .cpuPerformance: loc("CPU · Performance")
        case .cpuEfficiency: loc("CPU · Efficiency")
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
        PanelFrame(module: .sensors, subtitle: loc("\(sample?.readings.count ?? 0) sensors")) {
            if let sample, !sample.readings.isEmpty {
                averages(sample)
                RangePicker(range: Binding(get: { range }, set: setRange))
                TextField(loc("Search sensors"), text: $query).textFieldStyle(.roundedBorder)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(groups, id: \.self) { group in
                            section(group, readings: filtered(sample, group))
                        }
                    }
                }
                .frame(maxHeight: 340)
                Button(loc("Copy all")) { copy(sample) }
                    .buttonStyle(.plain)
                    .foregroundStyle(.tint)
                    .font(.system(size: 12))
            } else {
                Text(loc("No sensors available on this Mac"))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 80)
            }
        }
    }

    private func averages(_ sample: SensorSample) -> some View {
        HStack(spacing: 8) {
            average(loc("avg CPU"), sample.averageCPU, Palette.blue, groups: [.cpuPerformance, .cpuEfficiency], sample)
            average(loc("avg GPU"), sample.averageGPU, Palette.purple, groups: [.gpu], sample)
            average(loc("avg SoC"), sample.averageSoC, Palette.teal, groups: [.soc], sample)
        }
    }

    private func average(
        _ title: String,
        _ value: Double?,
        _ tint: Color,
        groups: [SensorGroup],
        _ sample: SensorSample
    ) -> some View {
        let members = sample.readings.filter { groups.contains($0.group) }
        let rows = TemperatureHover.rows(
            celsius: value,
            hottest: members.map(\.celsius).max(),
            peak: members.compactMap { tracker.track(for: $0.key)?.maximum }.max()
        )
        return VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 11)).foregroundStyle(tint)
            Text(value.map(Format.temperature) ?? "—")
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .hoverReadout(initialHover: hoveredAverage == title ? CGPoint(x: 8, y: 8) : nil) { _, _ in
            rows.map(\.tooltipRow)
        }
    }

    private func filtered(_ sample: SensorSample, _ group: SensorGroup) -> [SensorReading] {
        sample.readings.filter { reading in
            reading.group == group && (query.isEmpty
                || reading.key.localizedCaseInsensitiveContains(query)
                || group.title.localizedCaseInsensitiveContains(query))
        }
    }

    @ViewBuilder
    private func section(_ group: SensorGroup, readings: [SensorReading]) -> some View {
        if !readings.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(group.title).font(.system(size: 12, weight: .semibold))
                ForEach(Array(readings.enumerated()), id: \.element.id) { offset, reading in
                    row(reading, title: showsKeys ? reading.key : loc("Sensor \(offset + 1)"))
                }
            }
        }
    }

    private func row(_ reading: SensorReading, title: String) -> some View {
        SensorRow(
            reading: reading,
            title: title,
            points: tracker.track(for: reading.key)?.points(in: range, now: now) ?? [],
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

/// One sensor: its name, session range, a sparkline of the latest readings and the current value.
private struct SensorRow: View {
    let reading: SensorReading
    let title: String
    /// The readings of the range the panel is on.
    let points: [History<Double>.Point]
    let track: SensorTrack?
    let hovered: Bool
    /// The row under the cursor goes above the next ones, so the sparkline's readout is not covered.
    @State private var isOver = false

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 0)
            if let track {
                Text("\(Format.temperature(track.minimum)) – \(Format.temperature(track.maximum))")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .monospacedDigit()
                    .lineLimit(1)
                sparkline(track)
            }
            Text(Format.temperature(reading.celsius))
                .font(.system(size: 12, weight: .medium))
                .monospacedDigit()
                .frame(width: 42, alignment: .trailing)
                .hoverReadout { _, _ in
                    TemperatureHover.rows(celsius: reading.celsius, hottest: nil, peak: track?.maximum)
                        .map(\.tooltipRow)
                }
        }
        .onHover { isOver = $0 }
        .zIndex(isOver || hovered ? 1 : 0)
    }

    private func sparkline(_: SensorTrack) -> some View {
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
                    color: Palette.orange,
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
            height: 22,
            tooltipDate: Date.FormatStyle(date: .omitted, time: .standard).regional,
            initialHover: hovered ? points.last?.date : nil
        )
        .frame(width: 64)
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
