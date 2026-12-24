import GlassWorkCore
import SwiftUI

/// The user's own commands, run from the widget. They run in the app; this shows their state and output.
struct CommandsWidget: View {
    let size: WidgetSize
    let snapshot: WidgetSnapshot
    /// Draws the elapsed time of a running command as of this moment instead of counting live, for snapshots.
    var fixedNow: Date?

    private var commands: [UserCommand] {
        snapshot.commands
    }

    private func startedAt(_ command: UserCommand) -> Date? {
        snapshot.commandRuns?[command.id]
    }

    /// The one whose output is shown: the last one that failed, otherwise the latest finished one.
    private var focused: UserCommand? {
        let finished = commands.compactMap { command in
            snapshot.commandResults[command.id].map { (command, $0) }
        }
        let failed = finished.filter { $0.1.status != 0 && $0.1.wasStopped != true }
        let pick = failed.max { $0.1.finishedAt < $1.1.finishedAt }
            ?? finished.max { $0.1.finishedAt < $1.1.finishedAt }
        return pick?.0 ?? commands.first
    }

    var body: some View {
        if commands.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                header
                Spacer(minLength: 0)
                Text(loc("Add commands in Settings")).font(.system(size: 13)).foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
        } else {
            switch size {
            case .small, .medium: compact
            case .large: large
            case .extraLarge: extraLarge
            }
        }
    }

    private var header: some View {
        WidgetHeader(title: loc("Commands"), symbol: "terminal", tint: Palette.blue)
    }

    private var compact: some View {
        VStack(alignment: .leading, spacing: 6) {
            header
            ForEach(commands.prefix(size == .small ? 2 : 3)) { row($0) }
            Spacer(minLength: 0)
        }
    }

    private var large: some View {
        VStack(alignment: .leading, spacing: 6) {
            header
            ForEach(commands.prefix(4)) { row($0) }
            if let command = focused, let result = snapshot.commandResults[command.id], !result.tail.isEmpty,
               startedAt(command) == nil
            {
                Divider()
                outputBlock(result.tail, failed: result.status != 0 && result.wasStopped != true)
                    .lineLimit(4)
            }
            Spacer(minLength: 0)
        }
    }

    private var extraLarge: some View {
        HStack(alignment: .top, spacing: 18) {
            VStack(alignment: .leading, spacing: 7) {
                header
                ForEach(commands.prefix(6)) { row($0) }
                Spacer(minLength: 0)
            }
            .frame(width: 330, alignment: .leading)
            Divider()
            if let command = focused {
                details(command)
            }
        }
    }

    // MARK: Rows

    private func row(_ command: UserCommand) -> some View {
        let start = startedAt(command)
        return HStack(spacing: 8) {
            control(command, isRunning: start != nil)
            VStack(alignment: .leading, spacing: 1) {
                Text(command.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
                status(command, start: start)
            }
            Spacer(minLength: 0)
        }
    }

    /// Play starts it; while it runs the same place stops it. Commands that ask first run from Settings,
    /// where the question can be shown.
    @ViewBuilder
    private func control(_ command: UserCommand, isRunning: Bool) -> some View {
        if isRunning {
            WidgetActionButton(action: .stopCommand(command.id)) {
                Image(systemName: "stop.circle.fill").font(.system(size: 18)).foregroundStyle(Palette.orange)
            }
        } else if !command.asksFirst {
            WidgetActionButton(action: .runCommand(command.id)) {
                Image(systemName: "play.circle.fill").font(.system(size: 18)).foregroundStyle(Palette.blue)
            }
        } else {
            Image(systemName: "questionmark.circle").font(.system(size: 18)).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func status(_ command: UserCommand, start: Date?) -> some View {
        if let start {
            HStack(spacing: 4) {
                Text(loc("Running"))
                if let fixedNow {
                    Text(CompactDuration.localized(fixedNow.timeIntervalSince(start))).monospacedDigit()
                } else {
                    // The system counts this up by itself, so the elapsed time is live without a new snapshot.
                    Text(start, style: .timer).monospacedDigit()
                }
            }
            .font(.system(size: 11, design: .monospaced))
            .foregroundStyle(Palette.orange.asText)
        } else if let result = snapshot.commandResults[command.id] {
            Text(resultLine(result))
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(color(result).asText)
                .lineLimit(1)
        }
    }

    private func resultLine(_ result: CommandResult) -> String {
        let duration = CompactDuration.localized(result.duration)
        if result.wasStopped == true {
            return loc("Stopped · \(duration)")
        }
        return loc("Exit \(Int(result.status)) · \(duration)")
    }

    private func color(_ result: CommandResult) -> Color {
        if result.wasStopped == true { return Palette.orange }
        return result.status == 0 ? Palette.green : Palette.red
    }

    private func outputBlock(_ text: String, failed: Bool) -> some View {
        Text(text)
            .font(.system(size: 10, design: .monospaced))
            .foregroundStyle(failed ? Palette.red.asText : .secondary)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Details

    private func details(_ command: UserCommand) -> some View {
        let result = snapshot.commandResults[command.id]
        let isRunning = startedAt(command) != nil
        return VStack(alignment: .leading, spacing: 7) {
            Text(command.name).font(.system(size: 15, weight: .semibold)).lineLimit(1)
            Text(command.command)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(Palette.blue.asText)
                .lineLimit(1)
            if let result {
                Text(resultLine(result)).font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(color(result).asText)
            }
            Divider()
            WidgetSection(title: loc("Output"))
            // Only a short tail belongs in the snapshot; the app keeps the saved output.
            Text(result?.output.flatMap { $0.isEmpty ? nil : $0 } ?? loc("No output yet."))
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(result?.output?.isEmpty == false ? .primary : .tertiary)
                .lineLimit(14)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                if isRunning {
                    action(loc("action.stop"), .stopCommand(command.id), tint: Palette.orange)
                } else if !command.asksFirst {
                    action(loc("Run again"), .runCommand(command.id), tint: Palette.blue)
                }
                action(loc("Open in Terminal"), .openCommandInTerminal(command.id), tint: nil)
            }
            if result != nil {
                HStack(spacing: 6) {
                    action(loc("Copy output"), .copyCommandOutput(command.id), tint: nil)
                    action(loc("Show full output"), .showCommandOutput(command.id), tint: nil)
                }
            }
        }
    }

    private func action(_ title: String, _ action: WidgetCommand.Action, tint: Color?) -> some View {
        WidgetActionButton(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .widgetSolid(tint, in: .capsule)
        }
    }
}
