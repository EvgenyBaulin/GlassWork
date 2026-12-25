import GlassWorkCore
import SwiftUI
import WidgetKit

extension AITool {
    var tint: Color {
        switch self {
        case .claudeCode: Palette.orange
        case .codex: Palette.gray
        case .geminiCLI: Palette.blue
        case .openCode: Palette.teal
        case .copilotCLI: Palette.purple
        case .droid: Palette.green
        }
    }
}

/// Letter tile of a tool. There are no logos on purpose.
struct AIToolBadge: View {
    let tool: AITool
    var size: CGFloat = 22

    var body: some View {
        Text(verbatim: tool.initial)
            .font(.system(size: size * 0.55, weight: .bold))
            .frame(width: size, height: size)
            .widgetSolid(tool.tint, in: .rect(cornerRadius: size * 0.27))
    }
}

/// The tile of a tool that has gone, dimmed. A tool without a glyph of its own keeps its letter.
struct AIGoneTile: View {
    let tool: AITool

    private var glyph: String? {
        switch tool {
        case .codex: "AIGlyphHexagon"
        case .claudeCode: "AIGlyphAsterisk"
        default: nil
        }
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 4).fill(tool.tint)
            if let glyph {
                Image(glyph, bundle: .module)
            } else {
                Text(verbatim: tool.initial).font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
            }
        }
        .frame(width: 16, height: 16)
        .opacity(0.4)
    }
}

/// How close each tool is to its limits, from the tools' own local files.
struct AIUsageWidget: View {
    let context: TimeContext
    /// The limit bar under the cursor. Its row is drawn over the rows below, so the tooltip is not cut off.
    private struct BarKey: Hashable {
        let tool: AITool
        let kind: AIWindow.Kind
    }

    @State private var hovered: BarKey?
    /// Where snapshots start the cursor; live hovering is tracked by the bar itself.
    private let startsHovered: BarKey?

    init(context: TimeContext, initialHover: (tool: AITool, kind: AIWindow.Kind)? = nil) {
        self.context = context
        let start = initialHover.map { BarKey(tool: $0.tool, kind: $0.kind) }
        startsHovered = start
        _hovered = State(initialValue: start)
    }

    private var now: Date {
        context.now
    }

    /// Only tools that are found and signed in; the rest are listed in Settings.
    private var tools: [AIToolUsage] {
        context.snapshot.aiUsage?.widgetTools ?? []
    }

    /// The tool chosen for the widget when it has gone: not found, not signed in or switched off.
    private var gone: AITool? {
        context.snapshot.aiUsage?.unavailableWidgetTool
    }

    private func goneStatus(_ tool: AITool) -> AIToolStatus {
        context.snapshot.aiUsage?.status(of: tool) ?? .notFound
    }

    private var header: some View {
        WidgetHeader(title: ModuleID.aiUsage.title, symbol: "sparkle", tint: Palette.orange)
    }

    var body: some View {
        if context.snapshot.aiUsage == nil {
            WidgetChecking(symbol: "sparkle", tint: Palette.orange)
        } else if context.size == .small, let gone {
            unavailableSmall(gone)
        } else if let first = tools.first {
            switch context.size {
            case .small: small(first)
            case .medium:
                VStack(alignment: .leading, spacing: 8) {
                    header
                    unavailableNotice
                    HStack(alignment: .top, spacing: 14) {
                        ForEach(tools.prefix(2)) { column($0) }
                    }
                    Spacer(minLength: 0)
                }
            case .large:
                VStack(alignment: .leading, spacing: 8) {
                    header
                    unavailableNotice
                    ForEach(tools.prefix(3)) { section($0) }
                    Spacer(minLength: 0)
                }
            case .extraLarge:
                HStack(alignment: .top, spacing: 18) {
                    VStack(alignment: .leading, spacing: 8) {
                        header
                        unavailableNotice
                        ForEach(tools.prefix(3)) { section($0) }
                        Spacer(minLength: 0)
                    }
                    Divider()
                    sideColumn
                }
            }
        } else if context.size == .small {
            WidgetEmptyState(symbol: "sparkle", title: loc("No signed-in tools found"), tint: Palette.orange)
        } else {
            emptyState
        }
    }

    /// The small widget of a tool that has gone: what happened to it, as the tool's own card.
    private func unavailableSmall(_ tool: AITool) -> some View {
        let status = goneStatus(tool)
        return VStack(alignment: .leading, spacing: 0) {
            header
            HStack(spacing: 6) {
                AIGoneTile(tool: tool)
                Text(tool.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary).lineLimit(1)
            }
            .padding(.top, 13)
            Text(AIToolStatusText.headline(status))
                .font(.system(size: 20, weight: .bold))
                .minimumScaleFactor(0.7)
                .lineLimit(2)
                .padding(.top, 8)
            if status == .notFound {
                Text(verbatim: "~/\(tool.homeFolder) \(loc("missing"))")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.top, 6)
            }
            Spacer(minLength: 0)
        }
    }

    /// No signed-in tool at all: the icon, what to do about it and where the folders are picked.
    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            HStack(alignment: .top, spacing: 12) {
                ZStack(alignment: .topLeading) {
                    Image("AIGlyphSparkle", bundle: .module)
                        .foregroundStyle(.primary)
                        .offset(x: 4.667, y: 2.333)
                }
                .frame(width: 28, height: 28)
                .padding(.top, 2)
                VStack(alignment: .leading, spacing: 4) {
                    Text(loc("No AI tools found")).font(.system(size: 15, weight: .semibold))
                    let names = AITool.allCases
                    let (first, second, third) = (names[0].title, names[1].title, names[2].title)
                    Text(loc("Install \(first), \(second) or \(third), or point GlassWork to their data folders."))
                        .font(.system(size: 12))
                        .lineSpacing(1.5)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.top, 16)
            Spacer(minLength: 0)
        }
    }

    /// One line above the lists of the larger widgets: the chosen tool has gone, the others still show.
    @ViewBuilder
    private var unavailableNotice: some View {
        if let gone {
            HStack(spacing: 5) {
                AIToolBadge(tool: gone, size: 16)
                let name = gone.title
                let status = AIToolStatusText.title(goneStatus(gone))
                Text(loc("\(name) is unavailable: \(status)"))
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.orange.asText)
                    .lineLimit(1)
            }
        }
    }

    private func hover(_ tool: AITool, _ kind: AIWindow.Kind) -> CGPoint? {
        startsHovered == BarKey(tool: tool, kind: kind) ? CGPoint(x: 40, y: 2) : nil
    }

    private func small(_ usage: AIToolUsage) -> some View {
        let window = usage.peak(at: now)
        let share = window?.used(at: now) ?? 0
        return VStack(alignment: .leading, spacing: 3) {
            header
            HStack(spacing: 5) {
                AIToolBadge(tool: usage.tool, size: 16)
                Text(usage.tool.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
            }
            // A tool without limits but with its own spend shows that instead of an empty bar.
            let spend = window == nil ? usage.spend : nil
            if let spend {
                Text(AISpendText.today(spend)).font(.widgetFigure(30)).widgetAccentable()
                Text(AISpendText.unit(spend)).font(.system(size: 11)).foregroundStyle(.secondary)
                AISpendView(spend: spend, fontSize: 10)
            } else {
                Text(Format.percent(share)).font(.widgetFigure(30)).foregroundStyle(tint(share).asText)
                    .widgetAccentable()
                Text(window.map(windowTitle) ?? "").font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if spend == nil {
                ThinBar(
                    value: share,
                    tint: tint(share),
                    readout: window.map { AIWindowText.breakdown($0, now: now, tint: tint(share)) } ?? [],
                    initialHover: window.flatMap { hover(usage.tool, $0.kind) }
                )
            }
            if let window, let reset = resetText(window) {
                Text(reset).font(.system(size: 10)).foregroundStyle(.tertiary).lineLimit(1)
            }
        }
    }

    private func column(_ usage: AIToolUsage) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                AIToolBadge(tool: usage.tool, size: 16)
                Text(usage.tool.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 2)
                activity(usage)
            }
            windows(usage, showsResets: false)
            if let window = usage.peak(at: now), let reset = resetText(window) {
                Text(reset).font(.system(size: 10)).foregroundStyle(.tertiary).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .zIndex(hovered?.tool == usage.tool ? 1 : 0)
    }

    private func section(_ usage: AIToolUsage) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                AIToolBadge(tool: usage.tool)
                Text(usage.tool.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Spacer()
                activity(usage)
            }
            windows(usage, showsResets: true)
        }
        .zIndex(hovered?.tool == usage.tool ? 1 : 0)
    }

    @ViewBuilder
    private func windows(_ usage: AIToolUsage, showsResets: Bool) -> some View {
        if usage.windows.isEmpty, let spend = usage.spend {
            AISpendView(spend: spend, fontSize: 11)
        } else {
            ForEach(usage.windows, id: \.kind) { window in
                row(window, of: usage.tool, showsReset: showsResets)
            }
        }
    }

    private func row(_ window: AIWindow, of tool: AITool, showsReset: Bool) -> some View {
        let share = window.used(at: now)
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(windowTitle(window)).font(.system(size: 11)).lineLimit(1)
                if showsReset, let reset = resetText(window) {
                    Text(reset).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 2)
                Text(Format.percent(share))
                    .font(.system(size: 11, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(tint(share).asText)
            }
            ThinBar(
                value: share,
                tint: tint(share),
                readout: AIWindowText.breakdown(window, now: now, tint: tint(share)),
                initialHover: hover(tool, window.kind)
            )
        }
        .onHover { inside in
            let key = BarKey(tool: tool, kind: window.kind)
            if inside {
                hovered = key
            } else if hovered == key {
                hovered = nil
            }
        }
        .zIndex(hovered == BarKey(tool: tool, kind: window.kind) ? 1 : 0)
    }

    @ViewBuilder
    private func activity(_ usage: AIToolUsage) -> some View {
        if let updated = usage.updatedAt {
            Text(DeveloperText.relative(updated, to: now))
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private var sideColumn: some View {
        VStack(alignment: .leading, spacing: 8) {
            WidgetSection(title: loc("Next resets"))
            ForEach(nextResets, id: \.title) { item in
                WidgetFact(title: item.title, value: item.value)
            }
            Spacer(minLength: 0)
            Text(loc("Only counters and limits are read, never prompts or code."))
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
                .lineLimit(2)
        }
    }

    private var nextResets: [(title: String, value: String)] {
        tools.compactMap { usage in
            let soonest = usage.windows.compactMap(\.resetsAt).filter { $0 > now }.min()
            return soonest.map { (usage.tool.title, resetTime($0)) }
        }
    }

    private func windowTitle(_ window: AIWindow) -> String {
        AIWindowText.title(window.kind)
    }

    private func resetText(_ window: AIWindow) -> String? {
        guard let reset = window.resetsAt, reset > now else { return nil }
        let time = resetTime(reset)
        return window.used(at: now) >= 1 ? loc("Limit reached · back \(time)") : loc("Resets \(time)")
    }

    private func resetTime(_ date: Date) -> String {
        date.timeIntervalSince(now) < 86400
            ? date.timeText
            : AIWindowText.resetDay(date, from: now)
    }

    private func tint(_ share: Double) -> Color {
        if share >= context.snapshot.aiUsage?.warnLevel ?? AIUsageReading.alertShare {
            return Palette.red
        }
        return share >= 0.7 ? Palette.orange : Palette.green
    }
}
