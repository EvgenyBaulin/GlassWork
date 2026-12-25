import GlassWorkCore
import SwiftUI

/// Content shared by the floating restart panel and its snapshots.
public struct SessionUndoView: View {
    private let items: [String]
    private let seconds: Int
    private let cancel: () -> Void
    private let keep: () -> Void

    public init(items: [String], seconds: Int, cancel: @escaping () -> Void = {}, keep: @escaping () -> Void = {}) {
        self.items = items
        self.seconds = seconds
        self.cancel = cancel
        self.keep = keep
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label(loc("Restored after restart"), systemImage: "arrow.clockwise.circle")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(items.enumerated()), id: \.offset) { _, text in
                        Text(text)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .frame(height: CGFloat(min(items.count, 6)) * 24)
            VStack(alignment: .leading, spacing: 6) {
                ProgressView(value: Double(max(0, min(seconds, 10))), total: 10)
                    .accessibilityLabel(loc("Time to cancel restoration"))
                Text(loc("Closes in \(seconds) s"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            HStack {
                Button(loc("Cancel restoration"), action: cancel)
                    .accessibilityHint(loc("Turns off restored states and clears timers"))
                Spacer()
                Button(loc("Keep"), action: keep)
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(22)
        .frame(width: 380)
        .onExitCommand(perform: keep)
    }
}

public enum SessionRestoreSummary {
    /// `newlyFinished` limits the finished list to timers that ended while the app was away.
    public static func items(_ state: SessionState, now: Date, newlyFinished: Set<UUID> = []) -> [String] {
        var items: [String] = []
        let everyday = state.everyday
        if everyday.keepAwake {
            if let end = everyday.keepAwakeEnds {
                items.append(loc("Keep Awake until \(end.timeText)"))
            } else {
                items.append(loc("Keep Awake until turned off"))
            }
        }
        if state.fans.mode != .auto {
            let mode = switch state.fans.mode {
            case .max: loc("Max")
            case .custom: loc("Custom")
            case .curve: loc("By temperature")
            case .auto: loc("Auto")
            }
            items.append(loc("Fans — \(mode)"))
        }
        for timer in everyday.timers {
            let title = timer.title.isEmpty ? loc("Timer") : timer.title
            let left = timer.remaining(at: now).clockText
            items.append(timer.isPaused ? loc("\(title) — paused, \(left) left") : loc("\(title) — \(left) left"))
        }
        for timer in everyday.finishedTimers where newlyFinished.contains(timer.id) {
            let title = timer.title.isEmpty ? loc("Timer") : timer.title
            items.append(loc("\(title) — finished"))
        }
        if everyday.stopwatch != Stopwatch() {
            items.append(loc("Stopwatch — \(everyday.stopwatch.elapsed(at: now).clockText)"))
        }
        if state.charging.isToppingUp { items.append(loc("Charging — Top Up to 100%")) }
        if let end = state.netGuard.pauseEnds { items.append(loc("Network Protection paused until \(end.timeText)")) }
        return items
    }
}
