import GlassWorkCore
import SwiftUI

extension HealthLevel {
    var tint: Color {
        switch self {
        case .normal: Palette.green
        case .elevated: Palette.orange
        case .high: Palette.red
        }
    }

    /// Text of a value: white while all is well, colored once it needs a look.
    var valueStyle: AnyShapeStyle {
        self == .normal ? AnyShapeStyle(.primary) : AnyShapeStyle(tint.asText)
    }

    var word: String {
        switch self {
        case .normal: loc("Normal")
        case .elevated: loc("Elevated")
        case .high: loc("High")
        }
    }
}

/// What a check says in words, from the figures `MacHealthReport` kept.
struct HealthCheckText {
    let check: HealthCheck
    let snapshot: WidgetSnapshot
    let now: Date
    /// The small, medium and list rows: short names, and the free space alone even when it is low.
    var isCompact = false

    var name: String {
        switch check.kind {
        case .heat: loc("Heat")
        case .memory: memoryName
        case .swap: loc("Memory on disk")
        case .disk: diskName
        case .battery: batteryName
        case .timeMachine: loc("Time Machine")
        }
    }

    private var memoryName: String {
        loc("Memory")
    }

    private var diskName: String {
        if isCompact {
            return loc("Disk")
        }
        return loc("Startup disk")
    }

    private var batteryName: String {
        if isCompact {
            return loc("Battery")
        }
        return loc("Battery health")
    }

    /// The explanation under the name.
    var detail: String {
        switch check.kind {
        case .heat: heatDetail
        case .memory: memoryDetail
        case .swap: loc("\(precise(check.value)) written to disk")
        case .disk: loc("\(precise(check.value)) free of \(precise(check.other ?? 0))")
        case .battery: batteryDetail
        case .timeMachine: backupDetail
        }
    }

    /// The short verdict on the right.
    var value: String {
        switch check.kind {
        case .heat:
            switch check.level {
            case .normal: loc("Heat normal")
            case .elevated: loc("Heat elevated")
            case .high: loc("Heat high")
            }
        case .memory:
            switch check.level {
            case .normal: loc("Enough")
            case .elevated: loc("Running low")
            case .high: loc("Very low")
            }
        case .swap: precise(check.value)
        case .disk: diskWord
        case .battery: batteryWord
        case .timeMachine: backupWord
        }
    }

    private var diskWord: String {
        if isCompact {
            return precise(check.value)
        }
        if check.level == .normal {
            return loc("\(precise(check.value)) free")
        }
        return loc("Low")
    }

    private func precise(_ bytes: Double) -> String {
        LocalizedFormat.bytes(bytes)
    }

    /// The temperature, with the fans when the Mac reported them.
    private var heatDetail: String {
        let temperature = Format.temperature(check.value)
        guard let load = check.other else { return loc("CPU \(temperature)") }
        if load < MacHealthReport.quietFanLoad {
            return loc("CPU \(temperature), fans quiet")
        }
        return load >= MacHealthReport.fastFanLoad
            ? loc("CPU \(temperature), fans fast")
            : loc("CPU \(temperature), fans running")
    }

    private var memoryDetail: String {
        switch check.level {
        case .normal: loc("There is enough free memory")
        case .elevated: loc("Free memory is running low")
        case .high: loc("Very little free memory, apps may slow down")
        }
    }

    private var batteryDetail: String {
        let health = Format.percent(check.value)
        guard let cycles = check.other else { return health }
        return loc("\(health) · \(Int(cycles)) cycles")
    }

    private var batteryWord: String {
        switch check.level {
        case .normal: loc("Normal")
        case .elevated: loc("Fair")
        case .high: loc("Poor")
        }
    }

    private var backupDetail: String {
        guard let last = snapshot.timeMachine?.lastBackup else { return "" }
        let relative = LocalizedFormat.relative(last, to: now)
        return loc("Last backup \(relative)")
    }

    private var backupWord: String {
        let days = Int(check.value)
        switch days {
        case 0: return loc("Today")
        case 1: return loc("Yesterday")
        default: return loc("\(days) days")
        }
    }
}

/// Dots for a verdict, bars for an amount.
struct HealthIndicator: View {
    let check: HealthCheck
    var dot: CGFloat = 8
    var barWidth: CGFloat = 60
    var barHeight: CGFloat = 4

    var body: some View {
        if let fill = check.fill {
            ThinBar(value: fill, tint: barTint, height: barHeight)
                .frame(width: barWidth)
        } else {
            HealthDots(level: check.level, size: dot)
        }
    }

    var barTint: Color {
        check.kind == .disk && check.level == .normal ? Palette.cyan : check.level.tint
    }
}

/// Four dots: one lit when all is well, three when it is elevated, all four when high.
struct HealthDots: View {
    let level: HealthLevel
    let size: CGFloat

    var body: some View {
        HStack(spacing: size / 2) {
            ForEach(0 ..< 4, id: \.self) { index in
                Circle()
                    .fill(index < lit ? level.tint : Color.primary.opacity(0.15))
                    .frame(width: size, height: size)
            }
        }
        .widgetAccentable()
    }

    private var lit: Int {
        switch level {
        case .normal: 1
        case .elevated: 3
        case .high: 4
        }
    }
}

/// The round badge and verdict that open every size.
struct MacHealthTitle: View {
    let text: String
    var level: HealthLevel = .normal
    var badge: CGFloat = 16
    var font: CGFloat = 13

    var body: some View {
        HStack(spacing: badge > 16 ? 8 : 6) {
            ZStack {
                Circle().fill(level.tint)
                if level == .normal {
                    Image(badge > 16 ? "HealthCheck24" : "HealthCheck16", bundle: .module)
                        .renderingMode(.template)
                } else {
                    Text("!").font(.system(size: badge > 16 ? 15 : 11, weight: .bold))
                }
            }
            .foregroundStyle(.white)
            .frame(width: badge, height: badge)
            .widgetAccentable()
            Text(text)
                .font(.system(size: font, weight: .semibold))
                .foregroundStyle(level.valueStyle)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
    }
}

/// The 28 pt tile of the large sizes, with the clock glyph from the design.
struct HealthTile: View {
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        Image("HealthClock", bundle: .module)
            .renderingMode(.template)
            .foregroundStyle(.white)
            .frame(width: 28, height: 28)
            .background(
                renderingMode == .fullColor ? AnyShapeStyle(Palette.gray) : AnyShapeStyle(.white.opacity(0.18)),
                in: .rect(cornerRadius: 7)
            )
    }
}

/// The uptime figure with `up` beside it.
struct HealthUptime: View {
    let since: Date
    let now: Date
    let size: CGFloat
    var suffix: String = ""

    var body: some View {
        // The label goes first when the figure and the label do not fit side by side.
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .lastTextBaseline, spacing: 4) {
                Text(loc("On for"))
                    .font(.system(size: size > 40 ? 15 : size > 36 ? 13 : 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                figure.fixedSize(horizontal: true, vertical: false)
                if !suffix.isEmpty {
                    Text(verbatim: suffix)
                        .font(.system(size: size > 40 ? 15 : size > 36 ? 13 : 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            figure
        }
    }

    private var figure: some View {
        Text(CompactDuration.localized(now.timeIntervalSince(since)))
            .font(.system(size: size, weight: .heavy, design: .rounded))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
    }
}

/// What the large widget keeps of its parts for the height it has, so nothing runs past the padding. The design
/// height is the 382 pt of the widget less the padding; a smaller desktop widget gives up the summary line, then
/// the uptime, then rows, and shortens the rows before that.
struct MacHealthLargePlan: Equatable {
    static let designHeight: CGFloat = 350
    static let rowRange: ClosedRange<CGFloat> = 31 ... 40
    private static let bare: CGFloat = 75
    private static let summary: CGFloat = 19
    private static let uptime: CGFloat = 50

    var showsSummary: Bool
    var showsUptime: Bool
    var rows: Int
    var rowHeight: CGFloat

    static func make(height: CGFloat, checks: Int) -> MacHealthLargePlan {
        for (summary, uptime) in [(true, true), (false, true), (false, false)] {
            let fixed = bare + (summary ? Self.summary : 0) + (uptime ? Self.uptime : 0)
            if height - fixed >= CGFloat(checks) * rowRange.lowerBound {
                let each = ((height - fixed) / CGFloat(max(checks, 1))).rounded(.down)
                return MacHealthLargePlan(
                    showsSummary: summary, showsUptime: uptime, rows: checks, rowHeight: min(each, rowRange.upperBound)
                )
            }
        }
        let fit = max(Int((height - bare) / rowRange.lowerBound), 1)
        return MacHealthLargePlan(
            showsSummary: false, showsUptime: false, rows: min(fit, checks), rowHeight: rowRange.lowerBound
        )
    }
}

/// The same for the extra large widget: the chart and the rows give way first, then the suggestion.
struct MacHealthExtraLargePlan: Equatable {
    static let chartRange: ClosedRange<CGFloat> = 36 ... 90
    static let rowRange: ClosedRange<CGFloat> = 34 ... 52
    private static let chartDesign: CGFloat = 70
    private static let suggestion: CGFloat = 46
    private static let titles: CGFloat = 32

    var chartHeight: CGFloat
    var showsSuggestion: Bool
    var rowHeight: CGFloat

    static func make(height: CGFloat, checks: Int) -> MacHealthExtraLargePlan {
        let change = height - MacHealthLargePlan.designHeight
        let squeezed = chartDesign + change
        let hasSuggestion = squeezed >= chartRange.lowerBound
        // Without the suggestion the chart has its room back.
        let chart = hasSuggestion ? squeezed : chartDesign + change + suggestion
        let each = ((height - titles) / CGFloat(max(checks, 1))).rounded(.down)
        return MacHealthExtraLargePlan(
            chartHeight: min(max(chart, chartRange.lowerBound), chartRange.upperBound),
            showsSuggestion: hasSuggestion,
            rowHeight: min(max(each, rowRange.lowerBound), rowRange.upperBound)
        )
    }
}
