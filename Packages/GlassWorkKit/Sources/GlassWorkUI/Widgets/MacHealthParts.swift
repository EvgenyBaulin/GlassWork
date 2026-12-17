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
        self == .normal ? AnyShapeStyle(.primary) : AnyShapeStyle(tint)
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
    /// The medium widget names the free space even when it is low.
    var isCompact = false

    var name: String {
        switch check.kind {
        case .heat: loc("Heat")
        case .memory: loc("Memory")
        case .swap: loc("Swap")
        case .disk: loc("Startup disk")
        case .battery: loc("Battery health")
        case .timeMachine: loc("Time Machine")
        }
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
        case .heat, .memory: check.level.word
        case .swap: precise(check.value)
        case .disk: diskWord
        case .battery: batteryWord
        case .timeMachine: backupWord
        }
    }

    private var diskWord: String {
        if check.level == .normal || isCompact {
            return loc("\(precise(check.value)) free")
        }
        return loc("Low")
    }

    private func precise(_ bytes: Double) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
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
        case .normal: loc("Pressure normal")
        case .elevated: loc("Pressure elevated")
        case .high: loc("Pressure high, apps compressed")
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
        let relative = RelativeDateTimeFormatter().localizedString(for: last, relativeTo: now)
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
                .foregroundStyle(level == .normal ? AnyShapeStyle(.primary) : AnyShapeStyle(level.tint))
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
        HStack(alignment: .lastTextBaseline, spacing: 4) {
            Text(CompactDuration.format(now.timeIntervalSince(since)))
                .font(.system(size: size, weight: .heavy, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(loc("up") + suffix)
                .font(.system(size: size > 40 ? 15 : size > 36 ? 13 : 12))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }
}
