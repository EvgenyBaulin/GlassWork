import GlassWorkCore
import SwiftUI

/// What the Overview page shows. A plain value, so the page can be drawn from samples.
struct OverviewReadings {
    typealias Points = [History<Double>.Point]

    var cpu: Double?
    var memoryUsed: Double?
    var memoryTotal: Double?
    var diskFree: Double?
    var download: Double?
    var upload: Double?
    var batteryCharge: Double?
    var isCharging = false
    var celsius: Double?
    /// The sensors answered at least once, so a missing temperature is not on its way.
    var hasSensorSample = false
    var cpuPoints: Points = []
    var memoryPoints: Points = []
    var downloadPoints: Points = []
    var uploadPoints: Points = []
    var temperaturePoints: Points = []
    var apps: [AppUsage] = []
    var loadCoveredSeconds: Double?
}

extension OverviewReadings {
    @MainActor
    init(monitor: SystemMonitor, period: AppLoadPeriod = .minute) {
        cpu = monitor.cpu?.total
        memoryUsed = monitor.memory.map { Double($0.used) }
        memoryTotal = monitor.memory.map { Double($0.total) }
        diskFree = monitor.volumes.first.map { Double($0.free) }
        download = monitor.network?.download
        upload = monitor.network?.upload
        batteryCharge = monitor.battery?.charge
        isCharging = monitor.battery?.isCharging ?? false
        celsius = monitor.sensors?.celsius(for: monitor.temperatureSource)
        hasSensorSample = monitor.sensors != nil
        cpuPoints = monitor.points(.cpu, in: .minute)
        memoryPoints = monitor.points(.memory, in: .minute)
        downloadPoints = monitor.points(.download, in: .minute)
        uploadPoints = monitor.points(.upload, in: .minute)
        temperaturePoints = monitor.points(.temperature, in: .minute)
        let load = monitor.apps.loadHistory.result(over: period, at: Date())
        apps = load.apps
        loadCoveredSeconds = load.coveredSeconds
    }

    /// What stands in a card until the first reading arrives.
    private var collecting: String {
        loc("Collecting data…")
    }

    var cpuText: String {
        cpu.map { Format.percent($0) } ?? collecting
    }

    var memoryText: String {
        guard let memoryUsed, let memoryTotal else { return collecting }
        return loc("\(LocalizedFormat.size(memoryUsed)) of \(LocalizedFormat.size(memoryTotal))")
    }

    var diskText: String {
        diskFree.map { loc("\(LocalizedFormat.size($0)) free") } ?? collecting
    }

    var networkText: String {
        guard let download, let upload else { return collecting }
        return "↓ \(LocalizedFormat.rate(download, style: .precise))  ↑ \(LocalizedFormat.rate(upload, style: .precise))"
    }

    var batteryText: String? {
        batteryCharge.map { (isCharging ? "⚡︎ " : "") + Format.percent($0) }
    }

    var temperatureText: String {
        celsius.map(Format.temperature) ?? (hasSensorSample ? loc("No data") : collecting)
    }
}

/// The first section of the main window: how the Mac is doing now and over the last minute.
public struct OverviewSection: View {
    private let monitor: SystemMonitor
    private let settings: SettingsStore

    public init(monitor: SystemMonitor, settings: SettingsStore) {
        self.monitor = monitor
        self.settings = settings
    }

    public var body: some View {
        OverviewPage(
            readings: OverviewReadings(monitor: monitor, period: settings.settings.overviewLoadPeriod),
            loadPeriod: Binding(
                get: { settings.settings.overviewLoadPeriod },
                set: { value in settings.update(undoable: false) { $0.overviewLoadPeriod = value } }
            )
        )
    }
}

/// `chartHover` starts the charts as if the cursor were on them, for tests of the hover state.
struct OverviewPage: View {
    let readings: OverviewReadings
    var chartHover: Date?
    var loadPeriod: Binding<AppLoadPeriod> = .constant(.minute)

    var body: some View {
        MainSectionPage(
            heading: loc("How your Mac is doing"),
            message: loc("Right now and over the last minute.")
        ) {
            cards
            charts
            topApps
        }
    }

    private var cards: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                SummaryCard(title: loc("CPU"), value: readings.cpuText)
                SummaryCard(title: loc("Memory"), value: readings.memoryText)
                SummaryCard(title: loc("Disk"), value: readings.diskText)
            }
            HStack(spacing: 10) {
                SummaryCard(title: loc("Network"), value: readings.networkText)
                // A Mac without a battery simply has one card less.
                if let battery = readings.batteryText {
                    SummaryCard(title: loc("Battery"), value: battery)
                }
                SummaryCard(title: loc("Temperature"), value: readings.temperatureText)
            }
        }
    }

    private var charts: some View {
        Grid(horizontalSpacing: 10, verticalSpacing: 10) {
            GridRow {
                OverviewCard(title: loc("CPU")) {
                    chart([percentSeries("cpu", loc("CPU"), Palette.blue, readings.cpuPoints)], domain: 0 ... 1)
                }
                OverviewCard(title: loc("Memory")) {
                    chart(
                        [percentSeries("memory", loc("Memory"), Palette.green, readings.memoryPoints)],
                        domain: 0 ... 1
                    )
                }
            }
            GridRow {
                OverviewCard(title: loc("Network")) {
                    chart(networkSeries, mirrored: true)
                }
                OverviewCard(title: loc("Temperature")) {
                    chart([temperatureSeries], domain: 20 ... 110)
                }
            }
        }
    }

    private func percentSeries(
        _ id: String,
        _ title: String,
        _ color: Color,
        _ points: OverviewReadings.Points
    ) -> ChartSeries {
        ChartSeries(id: id, title: title, color: color, points: points, axisFormat: { Format.percent($0) }) {
            Format.percent($0, style: .precise)
        }
    }

    private var networkSeries: [ChartSeries] {
        [
            ChartSeries(
                id: "download",
                title: loc("Download"),
                color: Palette.teal,
                points: readings.downloadPoints,
                axisFormat: { "↓ \(LocalizedFormat.rate($0))" }
            ) {
                LocalizedFormat.rate($0, style: .precise)
            },
            ChartSeries(
                id: "upload",
                title: loc("Upload"),
                color: Palette.blue,
                points: readings.uploadPoints,
                axisFormat: { "↑ \(LocalizedFormat.rate($0))" }
            ) {
                LocalizedFormat.rate($0, style: .precise)
            },
        ]
    }

    private var temperatureSeries: ChartSeries {
        ChartSeries(
            id: "temperature",
            title: loc("Temperature"),
            color: Palette.red,
            points: readings.temperaturePoints,
            format: Format.temperature
        )
    }

    /// Taller than a panel's chart, to leave the plot its height next to the value and time labels.
    private func chart(
        _ series: [ChartSeries],
        domain: ClosedRange<Double>? = nil,
        mirrored: Bool = false
    ) -> some View {
        InteractiveChart(
            series: series,
            domain: domain,
            mirrored: mirrored,
            height: 104,
            initialHover: chartHover,
            axes: .lastMinute
        )
    }

    private var topApps: some View {
        OverviewLoadCard(
            apps: readings.apps, coveredSeconds: readings.loadCoveredSeconds, period: loadPeriod
        )
    }
}

/// A titled block of the page, in the same style as the cards above it.
private struct OverviewCard<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 12)).foregroundStyle(.secondary)
            content
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 12))
    }
}
