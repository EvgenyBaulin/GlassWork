import GlassWorkCore
import SwiftUI
import WidgetKit

/// The busiest apps. The medium size lists the ranking chosen in Settings; the large one adds a CPU / Memory
/// switch that the app applies, and the extra large one shows both rankings side by side.
struct TopAppsWidget: View {
    let size: WidgetSize
    let snapshot: WidgetSnapshot
    var initialHover: CGPoint?
    @Environment(\.widgetSlack) private var slack

    private var options: TopAppsOptions {
        snapshot.topAppsOptions ?? TopAppsOptions()
    }

    var body: some View {
        if options.ranked(snapshot, limit: 1).isEmpty {
            noData
        } else {
            switch size {
            case .large: large
            case .extraLarge: extraLarge
            default: compact
            }
        }
    }

    private var noData: some View {
        VStack(alignment: .leading, spacing: 8) {
            WidgetHeader(title: loc("Top Apps"), symbol: "cpu", tint: Palette.blue)
            WidgetEmptyState(symbol: "hourglass", title: loc("Not enough data yet"))
        }
    }

    private var compact: some View {
        let isMemory = options.ranking == .memory
        return VStack(alignment: .leading, spacing: 8) {
            WidgetHeader(
                title: loc("Top Apps"),
                symbol: isMemory ? ModuleID.memory.symbol : "cpu",
                tint: isMemory ? Palette.purple : Palette.blue
            )
            let limit = options.limit(for: size)
            TopProcessRows(
                processes: options.ranked(snapshot, limit: limit),
                limit: limit,
                ranking: options.ranking,
                showsBar: size != .small, preservesOrder: true,
                initialHover: initialHover
            )
        }
    }

    /// The tall sizes fit eight rows in the design. Each row is 22 pt with 14 between, so a widget with less room
    /// gives rows up, whole ones, and one with more room can take another.
    private func rows(_ ranking: TopAppsRanking) -> [ProcessUsage] {
        var chosen = options
        chosen.ranking = ranking
        let limit = min(options.limit(for: size), slack.rows(base: 8, pitch: AppRankRows.pitch))
        return chosen.ranked(snapshot, limit: limit)
    }

    private var large: some View {
        VStack(alignment: .leading, spacing: 0) {
            WidgetFrameHeader(module: .cpu, title: loc("Top Apps"), note: usageNote)
            if snapshot.topAppsHasRankingOverride == true {
                Text(options.ranking == .cpu ? loc("By CPU") : loc("By memory"))
                    .font(.caption).foregroundStyle(.secondary).padding(.top, 10)
            } else {
                RankingSwitch(selected: options.ranking).padding(.top, 10)
            }
            AppRankRows(
                processes: rows(options.ranking),
                ranking: options.ranking,
                barWidth: 126,
                valueWidth: 67,
                initialHover: initialHover
            )
            .padding(.top, 16)
            Spacer(minLength: 0)
        }
    }

    private var extraLarge: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                WidgetFrameHeader(module: .cpu, title: loc("Top Apps"))
                    .frame(width: 348)
                Spacer(minLength: 0)
                Text(
                    options.usesProcesses
                        ? loc("Individual processes; helpers have separate rows.")
                        : loc("Apps, not processes: helpers are added to their app.")
                )
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .multilineTextAlignment(.trailing)
                .minimumScaleFactor(0.85)
                .frame(width: 348, alignment: .trailing)
            }
            HStack(alignment: .top, spacing: 0) {
                column(.cpu, heading: loc("By CPU · \(cpuText) in use"), tint: Palette.blue)
                Divider().padding(.horizontal, 16)
                column(.memory, heading: memoryHeading, tint: Palette.green)
            }
            .padding(.top, 10)
        }
    }

    private func column(_ ranking: TopAppsRanking, heading: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(heading.uppercased())
                .font(.system(size: 10.5, weight: .semibold))
                .tracking(0.63)
                .foregroundStyle(tint.asText)
                .lineLimit(1)
            AppRankRows(
                processes: rows(ranking),
                ranking: ranking,
                barWidth: 132,
                valueWidth: 70,
                initialHover: ranking == options.ranking ? initialHover : nil
            )
            .padding(.top, 12)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private var cpuText: String {
        Format.percent(snapshot.cpu?.total ?? 0)
    }

    private var usageNote: String {
        options.ranking == .cpu ? loc("\(cpuText) in use") : memoryUsage
    }

    private var memoryUsage: String {
        guard let memory = snapshot.memory else { return "" }
        let used = topAppsMemoryText(memory.used)
        let total = topAppsMemoryText(memory.total)
        return loc("\(used) of \(total)")
    }

    private var memoryHeading: String {
        guard snapshot.memory != nil else { return loc("By memory") }
        return loc("By memory · \(memoryUsage)")
    }
}

/// CPU / Memory, as the segmented control of the design. A tap goes through the app, which saves the choice.
private struct RankingSwitch: View {
    let selected: TopAppsRanking

    var body: some View {
        HStack(spacing: 2) {
            segment(.cpu, title: loc("CPU"))
            segment(.memory, title: loc("Memory"))
        }
        .padding(2)
        .background(.primary.opacity(0.08), in: .rect(cornerRadius: 10))
    }

    private func segment(_ ranking: TopAppsRanking, title: String) -> some View {
        let isOn = ranking == selected
        return WidgetActionButton(action: .setTopAppsRanking(ranking)) {
            Text(title)
                .font(.system(size: 12, weight: isOn ? .semibold : .medium))
                .foregroundStyle(isOn ? .primary : .secondary)
                .padding(.horizontal, 14)
                .padding(.vertical, 4)
                .background(isOn ? Color.primary.opacity(0.2) : .clear, in: .rect(cornerRadius: 8))
        }
    }
}

/// Rows of tile, name, bar and value. Apps have no icon here, as the extension cannot read other apps, so the
/// tile carries the first letter.
struct AppRankRows: View {
    let processes: [ProcessUsage]
    let ranking: TopAppsRanking
    let barWidth: CGFloat
    let valueWidth: CGFloat
    var initialHover: CGPoint?

    /// The height of a row and the gap below it.
    static let pitch: CGFloat = 22 + 14

    private static let tiles = [
        Palette.blue, Palette.teal, Palette.pink, Palette.purple, Palette.red,
        Color(red: 0.294, green: 0.333, blue: 0.388), Palette.cyan,
    ]

    /// Which of the tile colours an app gets. It depends only on the name (FNV-1a, which unlike `hashValue` is the
    /// same in every run), so one app keeps one colour in both columns and between refreshes.
    static func tileIndex(for name: String) -> Int {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in name.utf8 {
            hash = (hash ^ UInt64(byte)) &* 0x0000_0100_0000_01B3
        }
        return Int(hash % UInt64(tiles.count))
    }

    var body: some View {
        let peak = max(processes.map(value).max() ?? 1, ranking == .cpu ? 0.1 : 1)
        VStack(alignment: .leading, spacing: 14) {
            ForEach(processes) { process in
                HStack(spacing: 10) {
                    Text(String(process.name.prefix(1)).uppercased())
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 22, height: 22)
                        .background(Self.tiles[Self.tileIndex(for: process.name)], in: .rect(cornerRadius: 5))
                    Text(process.name)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    ThinBar(
                        value: value(process) / peak,
                        tint: ranking == .cpu ? Palette.blue : Palette.green,
                        readout: [HoverRow(title: process.name, value: text(process))],
                        initialHover: process.id == processes.first?.id ? initialHover : nil
                    )
                    .frame(width: barWidth)
                    Text(text(process))
                        .font(.system(size: 13, weight: .semibold))
                        .monospacedDigit()
                        .frame(width: valueWidth, alignment: .trailing)
                }
            }
        }
    }

    private func value(_ process: ProcessUsage) -> Double {
        ranking == .cpu ? process.cpu : Double(process.memory)
    }

    private func text(_ process: ProcessUsage) -> String {
        if ranking == .cpu {
            return Format.percent(process.cpu / 100, style: .precise)
        }
        return topAppsMemoryText(process.memory)
    }
}

/// Memory with at most one decimal of a gigabyte: a second one only flickers.
private func topAppsMemoryText(_ bytes: UInt64) -> String {
    let value = Double(bytes)
    return LocalizedFormat.bytes(value < 1e9 ? value : (value / 1e8).rounded() * 1e8)
}
