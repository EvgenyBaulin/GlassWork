import GlassWorkCore
import SwiftUI

extension ItemContent {
    static func aiUsage(
        _ reading: AIUsageReading?,
        at date: Date = Date(),
        options: [String: String] = [:]
    ) -> ItemContent {
        let choice = options.choice(AIUsageOption.window, default: AIUsageWindowChoice.both)
        let reading = (AIUsageOption.chosenTool(options).map { reading?.only($0) } ?? reading)?.shown
        guard let peak = reading?.peak(at: date, choice: choice) else {
            if let usage = reading?.tools.first(where: { $0.windows.isEmpty && $0.spend != nil && !$0.isUnreadable }),
               let spend = usage.spend
            {
                var item = ItemContent(figure: AISpendText.today(spend), template: "100.0")
                item.detail = "\(usage.tool.title) · \(AISpendText.summary(spend)) · \(loc("This Mac's sessions"))"
                return item
            }
            var item = ItemContent(figure: "—", template: "100%")
            item.isDimmed = true
            return item
        }
        if choice == .both, let pair = bothWindows(reading, at: date) {
            return pair
        }
        let share = peak.window.used(at: date)
        var item = ItemContent(
            figure: Format.percent(share),
            alert: share >= reading?.warnLevel ?? AIUsageReading.alertShare ? Palette.orange : nil,
            template: "100%"
        )
        item.glyph = .ring(share)
        let reset = peak.window.resetsAt.map { " · \(loc("resets \($0.timeText)"))" }
        item.detail = "\(peak.tool.title) \(Format.percent(share))\(reset ?? "")"
        return item
    }
}

extension ItemContent {
    /// Short text for one window in the menu bar, such as "5h 42%".
    static func aiWindowText(_ kind: AIWindow.Kind, share: Double) -> String {
        let label = kind == .week ? loc("wk") : loc("5h")
        return "\(label) \(Format.percent(share))"
    }

    /// Both limits on two short lines. Nil when the tools report only one of them.
    fileprivate static func bothWindows(_ reading: AIUsageReading?, at date: Date) -> ItemContent? {
        guard let reading,
              let five = reading.peak(at: date, kind: .fiveHour),
              let week = reading.peak(at: date, kind: .week)
        else { return nil }
        let fiveShare = five.window.used(at: date)
        let weekShare = week.window.used(at: date)
        let top = max(fiveShare, weekShare)
        var item = ItemContent(
            figure: aiWindowText(.fiveHour, share: fiveShare),
            alert: top >= reading.warnLevel ? Palette.orange : nil,
            template: "wk 100%"
        )
        item.secondLine = aiWindowText(.week, share: weekShare)
        item.glyph = .ring(top)
        item.detail = "\(five.tool.title) \(aiWindowText(.fiveHour, share: fiveShare)) · "
            + "\(week.tool.title) \(aiWindowText(.week, share: weekShare))"
        return item
    }
}

struct AIUsagePanel: View {
    let reading: AIUsageReading?
    let refreshMinutes: Int
    var now = Date()
    /// A read is in flight: the footer says so and the refresh button spins.
    var isUpdating = false
    var onRefresh: () -> Void = {}
    @Environment(\.panelActions) private var actions

    var body: some View {
        PanelFrame(module: .aiUsage, subtitle: loc("Local files")) {
            if let reading {
                // Tools that are not found or not signed in are listed in Settings only.
                if reading.shownTools.isEmpty {
                    emptyState(reading)
                } else {
                    VStack(alignment: .leading, spacing: 16) {
                        KeyboardNavigationRows(reading.shownTools) { usage in
                            toolSection(usage)
                        }
                    }
                    footer(reading)
                }
            } else {
                PanelMessage(symbol: "sparkle", title: loc("Reading usage…"))
            }
        }
    }

    /// No tool on this Mac, or tools with nothing to show yet. A tool whose files could not be read is explained in
    /// Settings, where its row says why.
    @ViewBuilder
    private func emptyState(_ reading: AIUsageReading) -> some View {
        if reading.tools.isEmpty {
            AIUsageEmptyState(
                glyph: .sparkle,
                title: loc("No AI coding tools found"),
                message: loc(
                    "GlassWork reads the usage files of \(Self.list(AITool.allCases.map(\.title))). None were found on this Mac."
                )
            ) {
                HStack(spacing: 8) {
                    AIUsageButton(
                        title: isUpdating ? loc("Updating…") : loc("Scan Again"),
                        isPrimary: true,
                        action: onRefresh
                    )
                    .disabled(isUpdating)
                    AIUsageButton(title: loc("Learn More")) { actions.openSettings(.aiUsage) }
                }
            }
        } else if reading.tools.contains(where: \.isUnreadable) {
            PanelMessage(
                symbol: "sparkle",
                title: loc("No signed-in tools found"),
                detail: loc("See AI Usage in Settings.")
            )
        } else {
            let names = reading.tools.map(\.tool.title)
            AIUsageEmptyState(
                glyph: .chart,
                title: loc("No usage yet"),
                message: names.count == 1
                    ? loc("\(names[0]) is installed but has no sessions in the current 5-hour window or this week.")
                    :
                    loc(
                        "\(Self.list(names)) are installed but have no sessions in the current 5-hour window or this week."
                    )
            ) {
                EmptyView()
            }
        }
    }

    /// "A, B and C", without the comma before "and" that the list format would add.
    private static func list(_ names: [String]) -> String {
        guard let last = names.last, names.count > 1 else { return names.first ?? "" }
        return loc("\(names.dropLast().joined(separator: ", ")) and \(last)")
    }

    private func footer(_ reading: AIUsageReading) -> some View {
        HStack(spacing: 8) {
            Text(isUpdating ? loc("Updating…") : footerText(reading))
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer()
            Group {
                if isUpdating {
                    ProgressView().controlSize(.small)
                } else {
                    Button(action: onRefresh) {
                        PanelGlyph(kind: .refresh, box: 14)
                            .frame(width: 26, height: 26)
                            .background(.white.opacity(0.12), in: .rect(cornerRadius: 7))
                            .contentShape(.rect(cornerRadius: 7))
                    }
                    .buttonStyle(.plain)
                    .help(loc("Refresh now"))
                }
            }
            .frame(width: 26, height: 26)
        }
    }

    private func footerText(_ reading: AIUsageReading) -> String {
        loc("Updated \(DeveloperText.ago(reading.readAt, to: now)) · refresh every \(refreshMinutes) min")
    }

    /// "Now" for a read within the last minute, then "25 min ago".
    private func updatedText(_ date: Date) -> String {
        now.timeIntervalSince(date) < 60 ? loc("Now") : DeveloperText.ago(date, to: now)
    }

    private func toolSection(_ usage: AIToolUsage) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                AIToolPromptTile(tool: usage.tool)
                Text(usage.tool.title).font(.system(size: 13, weight: .semibold))
                Spacer()
                if let updated = usage.updatedAt {
                    Text(updatedText(updated))
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
            }
            // Shown tools always have limits or spend; "can't read" and "no usage" belong to Settings.
            if usage.windows.isEmpty, let spend = usage.spend {
                AISpendView(spend: spend)
            } else {
                ForEach(usage.windows, id: \.kind) { window in
                    windowRow(window)
                }
                if let spend = usage.spend {
                    AISpendView(spend: spend)
                }
            }
        }
    }

    private func windowRow(_ window: AIWindow) -> some View {
        let share = window.used(at: now)
        let tint = share >= reading?.warnLevel ?? AIUsageReading.alertShare ? Palette.orange : Palette.green
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(AIWindowText.title(window.kind)).font(.system(size: 11)).foregroundStyle(.secondary)
                Spacer()
                Text(Format.percent(share))
                    .font(.system(size: 11, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(tint.asText)
            }
            ThinBar(value: share, tint: tint, readout: AIWindowText.breakdown(window, now: now, tint: tint))
                .padding(.top, 4)
            if let caption = caption(window) {
                Text(caption).font(.system(size: 10)).foregroundStyle(.tertiary).padding(.top, 5)
            }
        }
    }

    private func caption(_ window: AIWindow) -> String? {
        guard let reset = window.resetsAt, reset > now else { return nil }
        let left = reset.timeIntervalSince(now)
        if left < 86400 {
            let time = reset.timeText
            return loc("Resets in \(ConnectionText.duration(left)) · \(time)")
        }
        return loc("Resets \(AIWindowText.resetDay(reset, from: now))")
    }
}

/// The tile of a tool in the panel: a dark square edged in the tool's colour, a prompt chevron and its letter.
struct AIToolPromptTile: View {
    let tool: AITool

    /// The colours the design gives each tool; the others keep their usual tint.
    private var color: Color {
        switch tool {
        case .claudeCode: Color(red: 0.851, green: 0.467, blue: 0.341)
        case .codex: Color(red: 0.063, green: 0.639, blue: 0.498)
        case .geminiCLI: Color(red: 0.310, green: 0.490, blue: 0.953)
        default: tool.tint
        }
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Image("AIPromptGlyph", bundle: .module)
                .renderingMode(.template)
                .resizable()
                .frame(width: 5, height: 7)
                .foregroundStyle(color)
                .offset(x: 3, y: 7.5)
            Text(verbatim: tool.initial)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(color)
                .frame(width: 14, height: 24)
                .offset(x: 8, y: -1)
        }
        .frame(width: 24, height: 24, alignment: .topLeading)
        .background(Color(red: 0.090, green: 0.090, blue: 0.102), in: .rect(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(color.opacity(0.55), lineWidth: 1))
        .accessibilityHidden(true)
    }
}

/// The empty states of the panel: a glyph on a soft purple disc, a title, a line of explanation and buttons.
struct AIUsageEmptyState<Actions: View>: View {
    let glyph: PanelGlyph.Kind
    let title: String
    let message: String
    @ViewBuilder let actions: Actions

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Circle().fill(Palette.purple.opacity(0.18))
                PanelGlyph(kind: glyph, box: 26, color: Palette.purple)
            }
            .frame(width: 48, height: 48)
            Text(title).font(.system(size: 14, weight: .semibold)).padding(.top, 14)
            Text(message)
                .font(.system(size: 12))
                .lineSpacing(16 - 14.32)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(width: 260)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 7)
            actions.padding(.top, 22)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 7)
    }
}

/// A button of the design: 28 high, radius 10; the primary one in the selection blue.
struct AIUsageButton: View {
    let title: String
    var isPrimary = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(isPrimary ? Color.white : Color.primary)
                .padding(.horizontal, 14)
                .frame(height: 28)
                .background(
                    isPrimary ? Color(red: 0.145, green: 0.388, blue: 0.922) : Color.primary.opacity(0.12),
                    in: .rect(cornerRadius: 10)
                )
                .contentShape(.rect(cornerRadius: 10))
        }
        .buttonStyle(.plain)
    }
}

/// Words shared by the panel and the widget.
enum AIWindowText {
    static func title(_ kind: AIWindow.Kind) -> String {
        switch kind {
        case .fiveHour: loc("5-hour window")
        case .week: loc("This week")
        case .month: loc("This month")
        }
    }

    /// What the hover over a limit bar shows: used and left, and when the window resets.
    static func breakdown(_ window: AIWindow, now: Date, tint: Color) -> [HoverRow] {
        let used = window.used(at: now)
        var rows = [
            HoverRow(title: loc("Used"), value: Format.percent(used, style: .precise), color: tint),
            HoverRow(title: loc("Left"), value: Format.percent(1 - used, style: .precise)),
        ]
        if let reset = window.resetsAt, reset > now {
            rows.append(HoverRow(title: loc("Resets"), value: resetDay(reset, from: now)))
        }
        return rows
    }

    /// A weekday within the week, a date further out (a monthly plan resets weeks away).
    static func resetDay(_ date: Date, from now: Date) -> String {
        date.timeIntervalSince(now) < 6 * 86400
            ? date.formatted(.dateTime.weekday(.abbreviated).hour().minute().regional)
            : date.formatted(.dateTime.month(.abbreviated).day())
    }
}
