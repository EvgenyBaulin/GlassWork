import GlassWorkCore
import SwiftUI
import WidgetKit

/// How the Mac is doing: uptime, a verdict and the checks behind it.
struct MacHealthWidget: View {
    let size: WidgetSize
    let snapshot: WidgetSnapshot
    let now: Date
    var chartHover: Date?
    @Environment(\.widgetSlack) private var slack

    private var report: MacHealthReport {
        MacHealthReport(snapshot: snapshot, now: now)
    }

    private var level: HealthLevel {
        report.needsAttention ? .elevated : .normal
    }

    /// Health is only claimed once the first full sample is in.
    private var hasSample: Bool {
        snapshot.memory != nil && !snapshot.volumes.isEmpty
    }

    var body: some View {
        let report = report
        if !hasSample {
            WidgetChecking(symbol: "waveform.path.ecg", tint: Palette.gray)
        } else {
            switch size {
            case .small: small(report)
            case .medium: medium(report)
            case .large: large(report)
            case .extraLarge: extraLarge(report)
            }
        }
    }

    private func text(_ check: HealthCheck, compact: Bool = false) -> HealthCheckText {
        HealthCheckText(check: check, snapshot: snapshot, now: now, isCompact: compact)
    }

    private func check(_ kind: HealthCheck.Kind, in report: MacHealthReport) -> HealthCheck? {
        report.checks.first { $0.kind == kind }
    }

    private var verdict: String {
        level == .normal ? loc("Running smoothly") : loc("Needs attention")
    }

    /// The weekday while it is within the week, the date after that.
    private func since(_ boot: Date) -> String {
        loc("Since \(bootDate(boot))")
    }

    /// The same in the middle of a line, after the uptime.
    private func sinceInline(_ boot: Date) -> String {
        loc("since \(bootDate(boot))")
    }

    private func bootDate(_ boot: Date) -> String {
        let recent = now.timeIntervalSince(boot) < 6 * 86400
        return LocalizedFormat.date(boot, template: recent ? "EEE jmm" : "MMM d jmm")
    }

    // MARK: Small and medium

    private func small(_ report: MacHealthReport) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            MacHealthTitle(text: verdict, level: level)
            if let boot = snapshot.bootTime {
                HealthUptime(since: boot, now: now, size: 36)
                    .padding(.top, 3)
                Text(since(boot)).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                    .padding(.top, 2)
            }
            Spacer(minLength: 0)
            VStack(spacing: 4) {
                ForEach(report.checks.prefix(3)) { check in
                    HStack(spacing: 4) {
                        Text(text(check, compact: true).name).font(.system(size: 11)).foregroundStyle(.secondary)
                            .lineLimit(1).minimumScaleFactor(0.7)
                        Spacer(minLength: 0)
                        // Words and the long swap label need the room the indicator would take.
                        let inWords = check.kind == .heat || check.kind == .memory
                        if !inWords, check.kind != .swap {
                            HealthIndicator(check: check, dot: 6, barWidth: 33, barHeight: 4)
                        }
                        value(check, size: 11, compact: true)
                            .minimumScaleFactor(0.7)
                            .frame(minWidth: inWords ? 76 : nil, alignment: .trailing)
                            .layoutPriority(1)
                    }
                }
            }
        }
    }

    private func medium(_ report: MacHealthReport) -> some View {
        HStack(alignment: .top, spacing: 15) {
            VStack(alignment: .leading, spacing: 0) {
                MacHealthTitle(text: verdict, level: level)
                if let boot = snapshot.bootTime {
                    HealthUptime(since: boot, now: now, size: 40).padding(.top, 8)
                    Text(since(boot)).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                        .padding(.top, 4)
                    Spacer(minLength: 0)
                    Text(
                        report.advice.contains(.restart)
                            ? loc("Restart to free up memory")
                            : loc("Last restart: \(LocalizedFormat.date(boot, template: "EEEE"))")
                    )
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .lineLimit(2)
                    .frame(width: 150, alignment: .leading)
                }
            }
            .frame(width: 144, alignment: .leading)
            Rectangle().fill(.primary.opacity(0.1)).frame(width: 1)
            VStack(spacing: 0) {
                ForEach(report.checks.prefix(5)) { check in
                    HStack(spacing: 7) {
                        Circle().fill(HealthIndicator(check: check).barTint).frame(width: 7, height: 7)
                            .widgetAccentable()
                        Text(text(check, compact: true).name).font(.system(size: 12)).foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Spacer(minLength: 0)
                        value(check, size: 12, compact: true).layoutPriority(1)
                    }
                    .frame(maxHeight: .infinity)
                }
            }
        }
    }

    private func value(_ check: HealthCheck, size: CGFloat, compact: Bool = false) -> some View {
        Text(text(check, compact: compact).value)
            .font(.system(size: size, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(check.level.valueStyle)
            .lineLimit(1)
    }

    // MARK: Large

    private func large(_ report: MacHealthReport) -> some View {
        let checks = report.checks.filter { $0.kind != .timeMachine }
        let plan = MacHealthLargePlan.make(height: MacHealthLargePlan.designHeight + slack.height, checks: checks.count)
        return VStack(alignment: .leading, spacing: 0) {
            header(note: checked)
            MacHealthTitle(text: verdict, level: level, badge: 24, font: 18).padding(.top, 10)
            if plan.showsSummary {
                Text(summary(report)).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                    .padding(.top, 4)
            }
            if plan.showsUptime, let boot = snapshot.bootTime {
                HealthUptime(since: boot, now: now, size: 36, suffix: " · " + sinceInline(boot))
                    .padding(.top, 6)
            }
            Rectangle().fill(.primary.opacity(0.1)).frame(height: 1).padding(.top, 10)
            largeRows(checks, plan: plan).padding(.top, 2)
            Spacer(minLength: 0)
        }
    }

    private func largeRows(_ checks: [HealthCheck], plan: MacHealthLargePlan) -> some View {
        VStack(spacing: 0) {
            ForEach(checks.prefix(plan.rows)) { check in
                row(
                    check,
                    titleSize: 13,
                    detailSize: 11,
                    indicatorX: 184 + min(slack.width, 0),
                    height: plan.rowHeight
                )
            }
        }
    }

    // MARK: Extra large

    private func extraLarge(_ report: MacHealthReport) -> some View {
        let plan = MacHealthExtraLargePlan.make(
            height: MacHealthLargePlan.designHeight + slack.height,
            checks: report.checks.count
        )
        return HStack(alignment: .top, spacing: 0) {
            extraLargeSummary(report, plan: plan)
                .frame(width: 348, alignment: .leading)
            Rectangle().fill(.primary.opacity(0.1)).frame(width: 1).padding(.leading, 16)
            VStack(alignment: .leading, spacing: 0) {
                Text(loc("Checks").uppercased())
                    .font(.system(size: 10.5, weight: .semibold))
                    .tracking(0.63)
                    .foregroundStyle(.secondary)
                    .padding(.top, 6)
                VStack(spacing: 0) {
                    ForEach(report.checks) { check in
                        row(check, titleSize: 14, detailSize: 12, indicatorX: 202, height: plan.rowHeight)
                    }
                }
                .padding(.top, 9)
                Spacer(minLength: 0)
            }
            .padding(.leading, 17)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func extraLargeSummary(_ report: MacHealthReport, plan: MacHealthExtraLargePlan) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            header(note: checked)
            MacHealthTitle(text: verdict, level: level, badge: 24, font: 18).padding(.top, 16)
            Text(summary(report)).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
                .padding(.top, 8)
            if let boot = snapshot.bootTime {
                HealthUptime(since: boot, now: now, size: 52).padding(.top, 8)
                Text(since(boot)).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
                    .padding(.top, 4)
            }
            if snapshot.displayOptions(.memory).showsHistory {
                Text(
                    (snapshot.displayOptions(.memory).period
                        .map { loc("Memory · last \(Int($0 / 60)) min") } ??
                        loc("Memory · last hour"))
                        .uppercased()
                )
                .font(.system(size: 10.5, weight: .semibold))
                .tracking(0.63)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .padding(.top, 22)
                pressureChart(report, height: plan.chartHeight).padding(.top, 5)
                HStack {
                    Text(
                        snapshot.displayOptions(.memory).period
                            .map { loc("\(Int($0 / 60)) min ago") } ?? loc("1 h ago")
                    )
                    Spacer()
                    Text(loc("Now"))
                }
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
                .padding(.top, 6)
            }
            Spacer(minLength: 0)
            if plan.showsSuggestion {
                suggestion(report)
            }
        }
    }

    private func row(
        _ check: HealthCheck,
        titleSize: CGFloat,
        detailSize: CGFloat,
        indicatorX: CGFloat,
        height: CGFloat
    ) -> some View {
        let words = text(check)
        return HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 1) {
                Text(words.name).font(.system(size: titleSize, weight: titleSize == 13 ? .medium : .semibold))
                    .lineLimit(1)
                Text(words.detail).font(.system(size: detailSize)).foregroundStyle(.tertiary).lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(width: indicatorX, alignment: .leading)
            HealthIndicator(check: check, dot: 8, barWidth: 48, barHeight: 4)
                .frame(height: titleSize > 13 ? 18 : 16, alignment: .center)
            Spacer(minLength: 4)
            value(check, size: titleSize == 13 ? 12 : 13, compact: true).layoutPriority(1)
        }
        .frame(height: height, alignment: .top)
    }

    private func header(note: String) -> some View {
        HStack(spacing: 10) {
            HealthTile()
            Text(loc("Mac Health")).font(.system(size: 15, weight: .semibold)).lineLimit(1)
            Spacer(minLength: 8)
            Text(note).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
        }
    }

    private var checked: String {
        loc("Checked \(LocalizedFormat.relative(snapshot.date, to: now))")
    }

    @ViewBuilder private func pressureChart(_ report: MacHealthReport, height: CGFloat) -> some View {
        let tint = (check(.memory, in: report)?.level ?? .normal).tint
        let points = snapshot.memoryPressureHistory ?? snapshot.memoryHistory ?? []
        if snapshot.displayOptions(.memory).showsHistory {
            InteractiveChart(
                series: [ChartSeries(
                    id: "pressure",
                    title: loc("Memory"),
                    color: tint,
                    points: points,
                    format: { Format.percent($0) }
                )],
                domain: 0 ... 1,
                height: height,
                initialHover: chartHover
            )
        }
    }

    @ViewBuilder
    private func suggestion(_ report: MacHealthReport) -> some View {
        if let advice = adviceText(report) {
            Text(advice)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
                .background(Palette.orange.opacity(0.18), in: .rect(cornerRadius: 10))
        }
    }

    // MARK: Words

    private func summary(_ report: MacHealthReport) -> String {
        let flagged = report.flagged
        guard !flagged.isEmpty else { return loc("Nothing needs your attention.") }
        let shown = flagged.prefix(flagged.count > 2 ? 1 : 2)
        let names = LocalizedFormat.list(shown.map { subject($0.kind) })
        switch flagged.count {
        case 1: return loc("1 thing needs a look: \(names).")
        case 2: return loc("2 things need a look: \(names).")
        default: return loc("\(flagged.count) things need a look, starting with \(names).")
        }
    }

    private func subject(_ kind: HealthCheck.Kind) -> String {
        switch kind {
        case .heat: loc("heat")
        case .memory: loc("memory")
        case .swap: loc("memory on disk")
        case .disk: loc("disk space")
        case .battery: loc("battery health")
        case .timeMachine: loc("backups")
        }
    }

    private func adviceText(_ report: MacHealthReport) -> String? {
        let steps = report.advice.prefix(2).map { step -> String in
            switch step {
            case .restart: loc("restart your Mac")
            case .freeDiskSpace: loc("free up disk space")
            case .coolDown: loc("let it cool down")
            case .batteryService: loc("have the battery checked")
            case .backUp: loc("run a backup")
            }
        }
        guard !steps.isEmpty else { return nil }
        return loc("Suggestion: \(LocalizedFormat.list(steps)).")
    }
}

/// The plain uptime widget: how long the Mac has run, with memory and swap.
struct UptimeWidget: View {
    let size: WidgetSize
    let snapshot: WidgetSnapshot
    let now: Date

    var body: some View {
        if snapshot.bootTime == nil, snapshot.memory == nil {
            WidgetChecking(symbol: "clock", tint: Palette.gray)
        } else {
            figures
        }
    }

    private var figures: some View {
        VStack(alignment: .leading, spacing: 8) {
            UptimeTitle(text: loc("Running smoothly"))
            if let boot = snapshot.bootTime {
                Text(CompactDuration.localized(now.timeIntervalSince(boot)))
                    .font(.system(size: 34, weight: .semibold, design: .rounded))
            }
            Spacer()
            if let memory = snapshot.memory {
                InfoRow(title: loc("Memory"), value: Format.percent(memory.usedShare))
                if snapshot.displayOptions(.memory).values.flag(ItemOption.showsSwap, default: true) { InfoRow(
                    title: loc("Memory on disk"),
                    value: LocalizedFormat.bytes(Double(memory.swapUsed))
                ) }
            }
        }
    }
}

/// The desktop gives a small widget less room than its nominal size, so the text shrinks instead of being cut.
struct UptimeTitle: View {
    let text: String

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "checkmark.circle.fill")
            Text(text).lineLimit(1).minimumScaleFactor(0.6)
        }
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(Palette.green.asText)
    }
}
