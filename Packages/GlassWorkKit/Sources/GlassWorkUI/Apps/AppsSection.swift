import Charts
import GlassWorkCore
import SwiftUI

/// Figure on a small card above the list.
struct SummaryCard: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 11)).foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 17, weight: .semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
    }
}

/// The last hour of one app in its row. Skips redrawing while its points stay the same: they change once a minute,
/// the figures next to it more often.
struct AppSparkline: View, Equatable {
    let points: [History<Double>.Point]
    let sort: AppUsageSort
    var hover: Date?

    nonisolated static func == (first: AppSparkline, second: AppSparkline) -> Bool {
        first.points == second.points && first.sort == second.sort && first.hover == second.hover
    }

    private var format: (Double) -> String {
        switch sort {
        case .cpu: Format.corePercent
        case .memory: LocalizedFormat.size
        }
    }

    var body: some View {
        InteractiveChart(
            series: [ChartSeries(
                id: "app",
                title: sort == .cpu ? loc("CPU") : loc("Memory"),
                color: Palette.blue,
                points: points,
                format: format
            )],
            height: 24,
            tooltipDate: Date.FormatStyle(date: .omitted, time: .shortened).regional,
            initialHover: hover
        )
    }
}

extension AppUsagePoint {
    func chartPoint(_ sort: AppUsageSort) -> History<Double>.Point {
        History.Point(date: date, value: sort == .cpu ? cpu : memory)
    }
}

/// Column widths, shared by the header and the rows.
private enum Column {
    static let name: CGFloat = 230
    /// The name and the history shrink when the window is narrower than the design; the figures keep their width.
    static let nameLeast: CGFloat = 90
    static let hourLeast: CGFloat = 56
    static let cpu: CGFloat = 54
    static let memory: CGFloat = 78
    static let hour: CGFloat = 120
    static let quit: CGFloat = 84
    static let spacing: CGFloat = 10
}

/// A figure on a card of the Apps section.
private struct AppsFigureCard: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 11)).foregroundStyle(SetupStyle.note)
            Text(value)
                .font(.system(size: 17, weight: .semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SetupStyle.card, in: .rect(cornerRadius: 10))
    }
}

/// What every app uses right now, heaviest first.
public struct AppsSection: View {
    private let monitor: SystemMonitor
    private let open: (AppUsage) -> Void
    private let now: Date?
    private let hoveredID: AppUsage.ID?
    private let sparklineHover: Date?
    private let sort: AppUsageSort
    private let settings: SettingsStore?

    /// - Parameter now: A fixed moment for tests, and `sort`, `hoveredID` and `sparklineHover` start them in a state.
    public init(
        monitor: SystemMonitor,
        settings: SettingsStore? = nil,
        now: Date? = nil,
        sort: AppUsageSort = .memory,
        hoveredID: AppUsage.ID? = nil,
        sparklineHover: Date? = nil,
        open: @escaping (AppUsage) -> Void
    ) {
        self.monitor = monitor
        self.settings = settings
        self.now = now
        self.hoveredID = hoveredID
        self.sparklineHover = sparklineHover
        self.open = open
        self.sort = sort
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(loc("What your apps use")).font(.system(size: 14, weight: .semibold))
                Text(loc("Every running app, heaviest first. Helpers count with the app they belong to."))
                    .font(.system(size: 12))
                    .foregroundStyle(SetupStyle.note)
                    .frame(minHeight: 16, alignment: .topLeading)
                AppsFigures(monitor: monitor)
                AppsTable(
                    store: monitor.apps, now: now, hoveredID: hoveredID, sparklineHover: sparklineHover,
                    sort: sort, settings: settings,
                    coreCount: monitor.cpuInfo.performanceCores + monitor.cpuInfo.efficiencyCores, open: open
                )
            }
            .padding(.horizontal, 24)
            .padding(.top, 12)
            .padding(.bottom, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// The two-second system readings invalidate only these figures, leaving the app table alone.
private struct AppsFigures: View {
    let monitor: SystemMonitor
    @Environment(\.windowIsVisible) private var isVisible
    @State private var readings = WindowReadings<Figures>()

    var body: some View {
        let values = readings.value(isVisible: isVisible) {
            Figures(
                cpu: monitor.cpu.map { Format.percent($0.total) } ?? "–",
                memory: memory, count: monitor.apps.apps.count
            )
        }
        return HStack(spacing: 10) {
            AppsFigureCard(title: loc("CPU"), value: values.cpu)
            AppsFigureCard(title: loc("Memory"), value: values.memory)
            AppsFigureCard(title: loc("Apps running"), value: "\(values.count)")
        }
    }

    private struct Figures {
        let cpu: String
        let memory: String
        let count: Int
    }

    private var memory: String {
        guard let memory = monitor.memory else { return "–" }
        let used = LocalizedFormat.bytes(Double(memory.used), style: .precise)
        return loc("\(used) of \(LocalizedFormat.bytes(Double(memory.total), style: .precise))")
    }
}

/// Reads the list and its history at the app sampler's pace, and keeps its last values while covered.
private struct AppsTable: View {
    let store: AppUsageStore
    let now: Date?
    let hoveredID: AppUsage.ID?
    let sparklineHover: Date?
    @State var sort: AppUsageSort
    let settings: SettingsStore?
    let coreCount: Int
    let open: (AppUsage) -> Void
    @State private var held: [AppUsage.ID]?
    @Environment(\.windowIsVisible) private var isVisible
    @State private var readings = WindowReadings<(apps: [AppUsage], history: AppUsageHistory)>()

    init(
        store: AppUsageStore, now: Date?, hoveredID: AppUsage.ID?, sparklineHover: Date?,
        sort: AppUsageSort, settings: SettingsStore?, coreCount: Int, open: @escaping (AppUsage) -> Void
    ) {
        self.store = store
        self.now = now
        self.hoveredID = hoveredID
        self.sparklineHover = sparklineHover
        _sort = State(initialValue: sort)
        self.settings = settings
        self.coreCount = coreCount
        self.open = open
    }

    private var data: (apps: [AppUsage], history: AppUsageHistory) {
        readings.value(isVisible: isVisible) { (store.apps, store.history) }
    }

    private var display: AppDisplayOptions {
        AppDisplayOptions(options: settings?.settings.module(.cpu)?.options ?? [:])
    }

    private var resolvedSort: AppUsageSort {
        settings?.settings.module(.cpu)?.options[ItemOption.appsSort].flatMap(AppUsageSort.init(rawValue:)) ?? sort
    }

    private var apps: [AppUsage] {
        let sorted = data.apps.sorted(by: resolvedSort)
        return held.map { sorted.arranged(following: $0) } ?? sorted
    }

    var body: some View {
        // Not lazy: rows register with keyboard navigation through preferences, which a lazy stack reports only
        // for the rows it has built, and it lays the card out a point off.
        VStack(spacing: 0) {
            header
            if data.apps.isEmpty {
                Text(loc("Reading what apps use…"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 24)
            }
            KeyboardNavigationRows(apps, activate: open) { app in
                row(app)
            }
        }
        // The card is as wide as the figures above it, however wide the window is; the columns stay on the left.
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(SetupStyle.card, in: .rect(cornerRadius: 10))
        // Holding the order keeps a row from sliding away from under the pointer as Quit is clicked.
        .onHover { inside in
            // A tracking-area refresh repeats "inside"; writing the same order again would re-render for nothing.
            let order = inside ? apps.map(\.id) : nil
            if held != order { held = order }
        }
    }

    private var header: some View {
        HStack(spacing: Column.spacing) {
            Text(loc("App")).frame(minWidth: Column.nameLeast, maxWidth: Column.name, alignment: .leading)
            if display.columns.contains(.cpu) { sortButton(loc("CPU"), .cpu).frame(
                width: Column.cpu,
                alignment: .trailing
            ) }
            if display.columns.contains(.memory) { sortButton(loc("Memory"), .memory).frame(
                width: Column.memory,
                alignment: .trailing
            ) }
            if display.columns.contains(.history) {
                Text(display.historyMinutes == 60 ? loc("1 hour") : loc("\(display.historyMinutes) minutes"))
                    .frame(minWidth: Column.hourLeast, maxWidth: Column.hour, alignment: .leading)
            }
            Spacer().frame(width: Column.quit)
        }
        .font(.system(size: 12))
        .foregroundStyle(.primary.opacity(0.5))
        .frame(height: 16)
        .padding(.vertical, 5)
    }

    private func sortButton(_ title: String, _ value: AppUsageSort) -> some View {
        Button {
            sort = value
            settings?.update { $0.update(.cpu) { $0.options[ItemOption.appsSort] = value.rawValue } }
        } label: {
            HStack(spacing: 2) {
                Text(title)
                if resolvedSort == value {
                    Image(systemName: "arrow.down").font(.system(size: 9, weight: .semibold))
                }
            }
            .fontWeight(resolvedSort == value ? .semibold : .regular)
            .lineLimit(1)
            .fixedSize()
        }
        .buttonStyle(.plain)
    }

    private func row(_ app: AppUsage) -> some View {
        let since = (now ?? Date()).addingTimeInterval(-Double(display.historyMinutes) * 60)
        let points = AppUsageHistory.thinned(data.history.points(for: app.id, since: since), limit: 30)
            .map { $0.chartPoint(resolvedSort) }
        return AppsTableRow(
            app: app,
            points: points,
            sort: resolvedSort,
            display: display,
            coreCount: coreCount,
            startsHovered: app.id == hoveredID,
            sparklineHover: app.id == hoveredID ? sparklineHover : nil
        ) { open(app) }
    }
}

private struct AppsTableRow: View {
    let app: AppUsage
    let points: [History<Double>.Point]
    let sort: AppUsageSort
    let display: AppDisplayOptions
    let coreCount: Int
    let startsHovered: Bool
    let sparklineHover: Date?
    let open: () -> Void
    @State private var isHovered: Bool?

    private var isActive: Bool {
        isHovered ?? startsHovered
    }

    var body: some View {
        HStack(spacing: Column.spacing) {
            HStack(spacing: 8) {
                AppGlyph(app: app, size: 24, isFlat: true)
                Text(app.name)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.primary.opacity(0.95))
                    .lineLimit(1)
            }
            .frame(minWidth: Column.nameLeast, maxWidth: Column.name, alignment: .leading)
            if display.columns.contains(.cpu) { Text(Format.corePercent(display.values.flag(
                ItemOption.normalizesCPU,
                default: false
            ) ? app.cpu / Double(max(1, coreCount)) : app.cpu)).frame(width: Column.cpu, alignment: .trailing) }
            if display.columns.contains(.memory) { Text(LocalizedFormat.size(Double(app.memory))).frame(
                width: Column.memory,
                alignment: .trailing
            ) }
            if display.columns.contains(.history) { AppSparkline(points: points, sort: sort, hover: sparklineHover)
                .equatable()
                .frame(minWidth: Column.hourLeast, maxWidth: Column.hour)
                .frame(height: 24)
            }
            // Keeps the column when there is no button, or the row would not line up with the others.
            Color.clear
                .frame(width: Column.quit, height: 1)
                .overlay(alignment: .leading) {
                    if isActive, !app.isProtected {
                        QuitCapsule(app: app)
                    }
                }
        }
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(.primary.opacity(0.9))
        .monospacedDigit()
        .frame(height: 32)
        .contentShape(.rect)
        .onHover { inside in if isHovered != inside { isHovered = inside } }
        .onTapGesture(perform: open)
        // The sparkline's readout hangs below the row and has to stay above the next one.
        .zIndex(isActive ? 1 : 0)
    }
}
