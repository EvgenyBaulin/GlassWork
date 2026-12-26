import GlassWorkCore
import SwiftUI

/// The click panel of a module.
public struct ModulePanel: View {
    private let module: ModuleID
    private let monitor: SystemMonitor

    public init(module: ModuleID, monitor: SystemMonitor) {
        self.module = module
        self.monitor = monitor
    }

    public var body: some View {
        switch module {
        case .updates: UpdatesPanel(model: monitor.softwareUpdates)
        case .overview: OverviewPanel(monitor: monitor)
        case .cpu: CPUPanel(monitor: monitor)
        case .memory: MemoryPanel(monitor: monitor)
        case .disk: DiskPanel(monitor: monitor)
        case .network: NetworkPanel(monitor: monitor)
        case .battery: BatteryPanel(monitor: monitor)
        case .gpu: GPUPanel(monitor: monitor)
        case .sensors: SensorsPanel(monitor: monitor)
        case .fans: FansPanel(monitor: monitor)
        case .uptime: UptimePanel(monitor: monitor)
        case .timers: TimersPanel(monitor: monitor)
        case .keepAwake: KeepAwakePanel(monitor: monitor)
        case .deviceBatteries: DeviceBatteriesPanel(monitor: monitor)
        case .calendar: CalendarPanel(monitor: monitor)
        case .endsIn: EndsInPanel(monitor: monitor)
        case .todos: TodosPanel(monitor: monitor)
        case .notes: NotesPanel(monitor: monitor)
        case .countdown: CountdownPanel(monitor: monitor)
        case .worldClocks: WorldClocksPanel(monitor: monitor)
        case .date: DatePanel(monitor: monitor)
        case .sunMoon: SunMoonPanel(monitor: monitor)
        case .colours: ColoursPanel(monitor: monitor)
        case .eject: EjectPanel(monitor: monitor)
        case .vpn:
            VPNPanel(reading: monitor.developer.vpn, since: monitor.developer.vpnSince, netGuard: monitor.netGuard)
        case _ where ModuleID.developerCollected.contains(module):
            DeveloperPanel(module: module, store: monitor.developer)
        case .weather: WeatherPanel(store: monitor.weather)
        case .rates: RatesPanel(store: monitor.rates)
        case .clipboard: ClipboardPanel(store: monitor.clipboard)
        case .shelf: ShelfPanel(store: monitor.shelf)
        case .nowPlaying: NowPlayingPanel(store: monitor.nowPlaying)
        case .counter: CounterPanel()
        case .breathe: BreathePanel()
        case .screenTime: ScreenTimePanel(log: monitor.activity.screenTime)
        case .qrCode: QRCodePanel()
        case .generator: GeneratorPanel()
        case .textTools: TextToolsPanel()
        case .shortcuts: ShortcutsPanel()
        case .calculator: CalculatorPanel()
        case .emoji: EmojiPanel()
        case .dictionary: DictionaryPanel()
        case .converter: ConverterPanel(rates: monitor.rates)
        case .github: GitHubPanel(monitor: monitor)
        case .endpoints: EndpointsPanel(monitor: monitor)
        case .simulators: SimulatorsPanel(store: monitor.simulators)
        case .timestamp: TimestampPanel()
        case .photoFrame: DockPhotoFrameCard(monitor: monitor)
        case .mirror: DockMirrorCard()
        default: EmptyView()
        }
    }
}

struct CPUPanel: View {
    let monitor: SystemMonitor
    @AppStorage(PanelRange.cpu) private var range = TieredHistory.Range.minute
    @Environment(\.panelActions) private var actions

    var body: some View {
        CPUPanelContent(
            cpu: monitor.cpu,
            info: monitor.cpuInfo,
            loadAverage: monitor.loadAverage,
            apps: monitor.apps.averaged(
                over: TopAppsOptions(options: actions.moduleOptions(.cpu)).averageOver,
                at: Date()
            ),
            processes: monitor.processes,
            history: monitor.apps.history,
            options: actions.moduleOptions(.cpu),
            points: { monitor.displayPoints(.cpu, module: .cpu, in: $0) },
            reachesBeforeStart: { monitor.reachesBeforeStart(.cpu, in: $0) },
            range: range,
            setRange: { range = $0 }
        )
    }
}

/// The CPU panel for a reading. Its range is kept by the caller, so the panel opens where it was left.
struct CPUPanelContent: View {
    let cpu: CPUSample?
    let info: CPUInfo
    let loadAverage: [Double]
    let apps: [AppUsage]
    var processes: [ProcessUsage] = []
    /// What each app used by the minute, for the busiest app at a moment of the chart.
    let history: AppUsageHistory
    let options: [String: String]
    let points: (TieredHistory.Range) -> [History<Double>.Point]
    let reachesBeforeStart: (TieredHistory.Range) -> Bool
    var range = TieredHistory.Range.minute
    var setRange: (TieredHistory.Range) -> Void = { _ in }
    /// Starts the chart as if the cursor were on this moment, for tests of the hover state.
    var initialHover: Date?
    @Environment(\.panelActions) private var actions

    var body: some View {
        let shown = points(range)
        PanelFrame(
            module: .cpu,
            subtitle: subtitle,
            footerTitle: loc("Open Activity Monitor"),
            footerAction: { actions.openApp("com.apple.ActivityMonitor") }
        ) {
            VStack(alignment: .leading, spacing: 0) {
                BigFigure(text: cpu.map { Format.percent($0.total) } ?? "—", size: 34, weight: .heavy)
                if let cpu, options.flag(ItemOption.splitsUserSystem, default: true) {
                    Text(
                        loc(
                            "User \(Format.percent(cpu.user)) · System \(Format.percent(cpu.system)) · Idle \(Format.percent(cpu.idle))"
                        )
                    )
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                }
            }
            if HardwareDisplayOptions(options: options).showsHistory {
                if HardwareDisplayOptions(options: options).period == nil {
                    RangePicker(range: Binding(get: { range }, set: setRange)).padding(.top, -3)
                }
                VStack(alignment: .leading, spacing: 4) {
                    InteractiveChart(
                        series: [
                            ChartSeries(
                                id: "cpu",
                                title: loc("CPU"),
                                color: Palette.blue,
                                points: shown,
                                axisFormat: { Format.percent($0) },
                                format: { Format.percent($0, style: .precise) }
                            ),
                            topAppSeries(shown),
                        ],
                        domain: 0 ... 1,
                        height: 56,
                        initialHover: initialHover,
                        areaOpacity: 0.22,
                        lineWidth: 1.6,
                        axes: .values
                    )
                    if let period = HardwareDisplayOptions(options: options).period {
                        Text(loc("Last \(Int(period / 60)) min")).font(.caption).foregroundStyle(.secondary)
                    } else {
                        RangeSummary(
                            range: range,
                            stats: RangeStats(shown),
                            reachesBeforeStart: reachesBeforeStart(range)
                        )
                    }
                }
                .padding(.top, 3)
            }
            Divider()
            PanelSection(
                title: loc("Cores"),
                caption: loc(
                    "\(info.performanceCores) Performance · \(info.efficiencyCores) Efficiency"
                )
            ) {
                CoreBars(
                    cores: cpu?.cores ?? [],
                    info: info,
                    showsEfficiency: options.flag(ItemOption.showsEfficiencyCores, default: true)
                )
            }
            Divider()
            PanelSection(title: loc("Using the most")) {
                if TopAppsOptions(options: options) == TopAppsOptions() {
                    TopApps(apps: apps, sort: .cpu, limit: options.number(ItemOption.topApps, default: 4))
                } else {
                    ProcessRankingRows(
                        apps: apps,
                        processes: processes,
                        options: options,
                        cores: info.performanceCores + info.efficiencyCores,
                        limit: options.number(ItemOption.topApps, default: 4)
                    )
                }
            }
            if loadAverage.count == 3 {
                Text(
                    loc(
                        "Load average  \(loadAverage.map { String(format: "%.2f", $0) }.joined(separator: " · "))"
                    )
                )
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
            }
        }
    }

    /// The busiest app at the hovered moment, in the readout only. The value of each point is its time, and the
    /// readout looks the app up from it, so nothing is searched until the cursor is over the chart.
    private func topAppSeries(_ shown: [History<Double>.Point]) -> ChartSeries {
        ChartSeries(
            id: "top-app",
            title: loc("Top app"),
            color: Palette.cyan,
            points: shown.map { History<Double>.Point(date: $0.date, value: $0.date.timeIntervalSince1970) },
            isPlotted: false,
            format: { topApp(at: Date(timeIntervalSince1970: $0)) }
        )
    }

    private func topApp(at date: Date) -> String {
        guard let busiest = history.busiest(at: date) else { return "—" }
        let name = apps.first { $0.id == busiest.id }?.name
            ?? busiest.id.split(separator: ".").last.map(String.init) ?? busiest.id
        return "\(name) \(String(format: "%.0f", busiest.cpu))%"
    }

    private var subtitle: String {
        // Without a reading there is no core count yet; "0 cores" would read as a real answer.
        cpu.map { loc("\(info.brand) · \($0.cores.count) cores") } ?? info.brand
    }
}

/// One vertical bar per core; hovering a bar shows its load.
struct CoreBars: View {
    let cores: [Double]
    let info: CPUInfo
    var showsEfficiency = true
    @State private var hovered: Int?

    /// macOS numbers efficiency cores first on Apple silicon.
    private var ordered: [Core] {
        cores.enumerated().map { index, load in
            Core(index: index, load: load, isPerformance: index >= info.efficiencyCores)
        }
        .sorted { $0.isPerformance && !$1.isPerformance }
        .filter { showsEfficiency || $0.isPerformance }
    }

    private struct Core {
        let index: Int
        let load: Double
        let isPerformance: Bool
    }

    /// Bars of 18 pt with 6 pt between them, narrower only when a Mac has more cores than fit. Each group is labelled
    /// under its first bar, and a hovered bar's load takes the place of its group's label.
    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            group(ordered.filter(\.isPerformance), label: loc("P-cores"))
            let efficiency = ordered.filter { !$0.isPerformance }
            if !efficiency.isEmpty {
                group(efficiency, label: loc("E-cores"))
            }
            Spacer(minLength: 0)
        }
    }

    private func group(_ group: [Core], label: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(group, id: \.index) { core in
                    bar(core.load, tint: core.isPerformance ? Palette.blue : Palette.cyan, index: core.index)
                        .frame(maxWidth: 18)
                }
            }
            .frame(height: 52)
            Text(group.contains { $0.index == hovered } ? readout : label)
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize()
        }
    }

    private var readout: String {
        guard let hovered, cores.indices.contains(hovered) else { return "" }
        return loc("Core \(hovered + 1): \(Format.percent(cores[hovered], style: .precise))")
    }

    private func bar(_ load: Double, tint: Color, index: Int) -> some View {
        GeometryReader { geometry in
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 4).fill(.quaternary)
                RoundedRectangle(cornerRadius: 3)
                    .fill(tint.opacity(hovered == nil || hovered == index ? 1 : 0.35))
                    .frame(height: max(geometry.size.height * load, 2))
            }
        }
        .onHover { hovered = $0 ? index : (hovered == index ? nil : hovered) }
    }
}

struct MemoryPanel: View {
    let monitor: SystemMonitor
    @Environment(\.panelActions) private var actions

    var body: some View {
        MemoryPanelContent(
            memory: monitor.memory,
            apps: monitor.apps.apps,
            points: monitor.displayPoints(.memory, module: .memory, in: .minute),
            showsSwap: actions.moduleOptions(.memory).flag(ItemOption.showsSwap, default: true),
            display: HardwareDisplayOptions(options: actions.moduleOptions(.memory))
        )
    }
}

/// Memory in use, a minute of pressure, what the memory holds and the apps that use the most.
struct MemoryPanelContent: View {
    let memory: MemorySample?
    let apps: [AppUsage]
    /// The used share over the last minute.
    let points: [History<Double>.Point]
    var showsSwap = true
    var display = HardwareDisplayOptions()
    @Environment(\.panelActions) private var actions

    var body: some View {
        PanelFrame(
            module: .memory,
            // Before the first reading there is no total to show, and zero would be a wrong one.
            subtitle: memory.map { loc("\(MemoryText.bytes($0.total)) unified memory") } ?? loc("Collecting data…"),
            footerTitle: loc("Open Activity Monitor"),
            footerAction: { actions.openApp("com.apple.ActivityMonitor") }
        ) {
            VStack(alignment: .leading, spacing: 0) {
                BigFigure(
                    text: memory
                        .map {
                            display.values
                                .choice(ItemOption.memoryFigure, default: MemoryFigure.share) == .gigabytes ? Format
                                .bytes(Double($0.used)) : Format.percent($0.usedShare)
                        } ?? "—",
                    size: 34,
                    weight: .heavy
                )
                if let memory {
                    Text(loc("\(MemoryText.bytes(memory.used)) of \(MemoryText.bytes(memory.total)) in use"))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
            if let memory {
                pressure(memory)
                Divider()
                breakdown(memory)
            }
            Divider()
            PanelSection(title: loc("Using the most")) {
                TopApps(apps: apps, sort: .memory, limit: 4)
            }
        }
    }

    /// Twenty bars of 13.5 pt, each the average of a twentieth of the minute.
    static func bars(_ points: [History<Double>.Point], count: Int = 20) -> [History<Double>.Point] {
        guard points.count > count else { return points }
        return (0 ..< count).compactMap { index in
            let slice = points[index * points.count / count ..< (index + 1) * points.count / count]
            guard let last = slice.last else { return nil }
            return History.Point(date: last.date, value: slice.map(\.value).reduce(0, +) / Double(slice.count))
        }
    }

    private func pressure(_ memory: MemorySample) -> some View {
        let (title, tint): (String, Color) = switch memory.pressure {
        case .normal: (loc("Low"), Palette.green)
        case .warning: (loc("Medium"), Palette.orange)
        case .critical: (loc("High"), Palette.red)
        }
        return VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                Text(loc("Memory pressure")).font(.system(size: 12, weight: .semibold))
                Spacer()
                Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(tint.asText)
            }
            if display.showsHistory { PressureBars(points: Self.bars(points), tint: tint) }
        }
    }

    private func breakdown(_ memory: MemorySample) -> some View {
        let parts = [
            MemoryPart(title: loc("App"), bytes: memory.app, tint: Palette.green),
            MemoryPart(title: loc("Wired"), bytes: memory.wired, tint: Palette.orange),
            MemoryPart(title: loc("Compressed"), bytes: memory.compressed, tint: Palette.purple),
            MemoryPart(title: loc("Cached"), bytes: memory.cached, tint: Palette.cyan),
        ]
        return VStack(alignment: .leading, spacing: 0) {
            Text(loc("Breakdown")).font(.system(size: 12, weight: .semibold))
            StackedBar(
                parts: parts.map { StackedPart(title: $0.title, bytes: $0.bytes, tint: $0.tint) },
                total: memory.total
            )
            .padding(.top, 7)
            Grid(alignment: .leading, horizontalSpacing: 6, verticalSpacing: 7) {
                GridRow { legend(parts[0]); legend(parts[1]) }
                GridRow { legend(parts[2]); legend(parts[3]) }
            }
            .padding(.trailing, 6)
            .padding(.top, 10)
            if showsSwap {
                HStack {
                    Text(loc("Swap used")).foregroundStyle(.secondary)
                    Spacer()
                    Text(loc("\(MemoryText.bytes(memory.swapUsed)) of \(MemoryText.bytes(memory.swapTotal))"))
                        .font(.system(size: 12, design: .monospaced))
                }
                .font(.system(size: 12))
                .padding(.top, 15)
                Text(loc("Disk used as memory when RAM runs out"))
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                    .padding(.top, 2)
            }
        }
    }

    private struct MemoryPart {
        let title: String
        let bytes: UInt64
        let tint: Color
    }

    private func legend(_ part: MemoryPart) -> some View {
        HStack(spacing: 5) {
            Circle().fill(part.tint).frame(width: 7, height: 7)
            Text(part.title).foregroundStyle(.secondary)
            Spacer(minLength: 4)
            Text(MemoryText.bytes(part.bytes)).font(.system(size: 11, design: .monospaced))
        }
        .font(.system(size: 11))
        .frame(maxWidth: .infinity)
    }
}

/// The used share as bars of 13.5 pt with 2 pt between them, the newest on the right; hovering one shows its value.
struct PressureBars: View {
    let points: [History<Double>.Point]
    let tint: Color
    private static let height: CGFloat = 36

    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(points, id: \.date) { point in
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(tint)
                    .frame(maxWidth: 13.5)
                    .frame(height: max(Self.height * min(point.value, 1), 1))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: Self.height, alignment: .bottomTrailing)
        .frame(height: Self.height)
        .hoverReadout { location, size in
            guard !points.isEmpty, size.width > 0 else { return nil }
            let index = min(max(Int(location.x / size.width * Double(points.count)), 0), points.count - 1)
            let point = points[index]
            return [
                HoverRow(title: loc("Used"), value: Format.percent(point.value, style: .precise), color: tint)
                    .tooltipRow,
            ]
        }
    }
}

struct GPUPanel: View {
    let monitor: SystemMonitor
    @AppStorage(PanelRange.gpu) private var range = TieredHistory.Range.minute

    var body: some View {
        GPUPanelContent(
            gpus: monitor.gpus,
            points: { monitor.displayPoints(.gpu, module: .gpu, in: $0) },
            display: HardwareDisplayOptions(options: monitor.hardwareOptions[ModuleID.gpu.rawValue] ?? [:]),
            range: range,
            setRange: { range = $0 }
        )
    }
}

/// The GPU panel for a list of GPUs. The history is the first GPU's, the one the module shows.
struct GPUPanelContent: View {
    let gpus: [GPUSample]
    let points: (TieredHistory.Range) -> [History<Double>.Point]
    var display = HardwareDisplayOptions()
    /// Kept by the caller, so the panel opens on the range it was left on.
    var range = TieredHistory.Range.minute
    var setRange: (TieredHistory.Range) -> Void = { _ in }

    var body: some View {
        let first = gpus.first
        PanelFrame(module: .gpu, subtitle: first?.name ?? "") {
            VStack(alignment: .leading, spacing: 0) {
                BigFigure(text: first?.utilization.map { Format.percent($0) } ?? "—", size: 34, weight: .heavy)
                if first?.isReported == true {
                    Text(loc("Device utilisation")).font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            if first?.isReported == true, display.showsHistory {
                if display.period == nil {
                    RangePicker(range: Binding(get: { range }, set: setRange)).padding(.top, -1)
                }
                VStack(alignment: .leading, spacing: 4) {
                    InteractiveChart(
                        series: [ChartSeries(
                            id: "gpu",
                            title: loc("GPU"),
                            color: Palette.purple,
                            points: points(range),
                            axisFormat: { Format.percent($0) },
                            format: { Format.percent($0, style: .precise) }
                        )],
                        domain: 0 ... 1,
                        height: 56,
                        areaOpacity: 0.22,
                        lineWidth: 1.6,
                        axes: .values
                    )
                    if let period = display.period {
                        Text(loc("Last \(Int(period / 60)) min")).font(.caption).foregroundStyle(.secondary)
                    } else { RangeSummary(range: range) }
                }
            }
            KeyboardNavigationRows(gpus) { gpu in
                Divider()
                block(gpu)
            }
        }
    }

    /// Bars for the renderer and tiler, then the memory and where the figures come from, at the design's row pitch.
    private func block(_ gpu: GPUSample) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if gpus.count > 1 {
                Text(gpu.name)
                    .font(.system(size: 12, weight: .semibold))
                    .frame(height: 24, alignment: .top)
            }
            if gpus.count > 1 || !gpu.isReported {
                shareRow(loc("Utilization"), gpu.utilization).frame(height: 24, alignment: .top)
            }
            shareRow(loc("Renderer"), gpu.renderer).frame(height: 24, alignment: .top)
            shareRow(loc("Tiler"), gpu.tiler).frame(height: 28, alignment: .top)
            factRow(loc("GPU memory in use"), gpu.memoryInUse > 0 ? MemoryText.bytes(gpu.memoryInUse) : "—")
                .frame(height: 22, alignment: .top)
            factRow(loc("Source"), "IOAccelerator")
        }
    }

    private func shareRow(_ title: String, _ value: Double?) -> some View {
        HStack(spacing: 0) {
            Text(title).frame(width: 104, alignment: .leading)
            if let value {
                ThinBar(value: value, tint: Palette.purple).frame(width: 150)
            }
            Spacer(minLength: 8)
            Text(share(value)).font(.system(size: 12, design: .monospaced)).foregroundStyle(.secondary)
        }
        .font(.system(size: 12))
    }

    private func factRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value).font(.system(size: 12, design: .monospaced))
        }
        .font(.system(size: 12))
    }

    /// A missing figure is not a quiet GPU, so it reads as such instead of 0%.
    private func share(_ value: Double?) -> String {
        value.map { Format.percent($0) } ?? loc("Not reported")
    }
}
