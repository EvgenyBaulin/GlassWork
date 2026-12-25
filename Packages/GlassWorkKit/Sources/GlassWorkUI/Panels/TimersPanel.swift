import GlassWorkCore
import SwiftUI

struct TimersPanel: View {
    let monitor: SystemMonitor
    /// Fixed by tests; the panel reads the clock itself.
    var fixedNow: Date?
    @State private var typed = ""
    @FocusState private var isTyping: Bool
    @Environment(\.panelActions) private var actions
    @Environment(\.colorScheme) private var scheme

    private var presets: [Int] {
        TimerPresets.parse(actions.moduleOptions(.timers)[ItemOption.timerPresets])
    }

    var body: some View {
        let store = monitor.everyday
        let running = store.data.timers.count { !$0.isPaused }
        let isEmpty = store.data.timers.isEmpty && store.data.finishedTimers.isEmpty
        PanelFrame(module: .timers, subtitle: running == 0 ? loc("None running") : loc("\(running) running")) {
            VStack(alignment: .leading, spacing: 0) {
                if !isEmpty {
                    VStack(alignment: .leading, spacing: 16) {
                        KeyboardNavigationRows(
                            store.data.finishedTimers,
                            activate: { store.dismissFinishedTimer($0.id) }
                        ) { timer in
                            FinishedTimerRow(timer: timer) { store.dismissFinishedTimer(timer.id) }
                        }
                        KeyboardNavigationRows(
                            store.data.timers,
                            activate: { toggleTimer($0, store: store) }
                        ) { timer in
                            row(
                                timer,
                                store: store
                            )
                        }
                    }
                    EverydayDivider().padding(.top, 18).padding(.bottom, 11)
                }
                EverydayCaps(title: loc("Start a timer")).padding(.bottom, 6)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 8) {
                    KeyboardNavigationRows(presets, id: \.self, activate: { value in
                        store.startTimer(title: Self.presetTitle(value), duration: TimeInterval(value * 60))
                    }, columns: 4) { value in
                        Button(Self.presetTitle(value)) {
                            store.startTimer(title: Self.presetTitle(value), duration: TimeInterval(value * 60))
                        }
                        .buttonStyle(EverydayButtonStyle(kind: .secondary, fills: true))
                    }
                }
                EverydayCaps(title: loc("Custom")).padding(.top, 14).padding(.bottom, 6)
                custom(store)
                pomodoro(store).padding(.top, 14)
            }
        }
    }

    /// "10 min", or whole hours as "1 hr".
    static func presetTitle(_ minutes: Int) -> String {
        minutes >= 60 && minutes % 60 == 0 ? loc("\(minutes / 60) hr") : loc("\(minutes) min")
    }

    /// "7:30 Pasta": the longest start that reads as a duration, and the rest as the timer's name.
    static func parseEntry(_ text: String) -> (seconds: TimeInterval, name: String?)? {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        for count in stride(from: words.count, through: 1, by: -1) {
            if let seconds = TimerDuration.parse(words.prefix(count).joined(separator: " ")) {
                let name = words.dropFirst(count).joined(separator: " ")
                return (seconds, name.isEmpty ? nil : name)
            }
        }
        return nil
    }

    private func custom(_ store: EverydayStore) -> some View {
        let ink = EverydayInk(scheme: scheme)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                TextField("", text: $typed, prompt: Text(loc("e.g. 7:30 Pasta")).foregroundStyle(ink.faint))
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(ink.strong)
                    .focused($isTyping)
                    .padding(.horizontal, 8)
                    .frame(height: 30)
                    .background(ink.fill, in: .rect(cornerRadius: 10))
                    .overlay {
                        RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(Palette.blue.opacity(isTyping ? 0.9 : 0), lineWidth: 2)
                    }
                    .onSubmit { startCustom(store) }
                Button {
                    startCustom(store)
                } label: {
                    // At least 76 pt with the style's padding, and wider where the word needs it.
                    Text(loc("Start")).frame(minWidth: 48)
                }
                .buttonStyle(EverydayButtonStyle())
                .disabled(Self.parseEntry(typed) == nil)
            }
            Text(loc("Type 90s, 7:30 or 1h 15m, then an optional name"))
                .font(.system(size: 11))
                .foregroundStyle(ink.caption)
        }
    }

    private func startCustom(_ store: EverydayStore) {
        guard let entry = Self.parseEntry(typed) else { return }
        store.startTimer(title: entry.name ?? entry.seconds.clockText, duration: entry.seconds)
        typed = ""
    }

    private func pomodoro(_ store: EverydayStore) -> some View {
        let session = store.data.pomodoro ?? PomodoroSession()
        let state = session.state(at: fixedNow ?? Date())
        return VStack(alignment: .leading, spacing: 6) {
            EverydayCaps(title: loc("Pomodoro"))
            HStack {
                Text(
                    state.map { loc("\($0.round) of \(session.roundsPerSet)") }
                        ?? loc("\(session.focusMinutes) min of work, \(session.shortBreakMinutes) min of rest")
                )
                .font(.system(size: 12))
                .foregroundStyle(EverydayInk(scheme: scheme).normal)
                Spacer()
                Button(session.isRunning ? loc("action.stop") : loc("Start")) { store.togglePomodoro() }
                    .buttonStyle(EverydayButtonStyle(kind: .secondary))
            }
        }
    }

    /// The ring of time left, the name and when it ends, the time left, and pause and remove.
    private func row(_ timer: CountdownTimer, store: EverydayStore) -> some View {
        let ink = EverydayInk(scheme: scheme)
        let now = fixedNow ?? Date()
        let left = timer.remaining(at: now)
        let end = now.addingTimeInterval(left).formatted(Date.FormatStyle(date: .omitted, time: .shortened).regional)
        let detail = timer.isPaused ? loc("Paused") : loc("Ends \(end)")
        return HStack(spacing: 10) {
            RingGauge(value: left / max(timer.duration, 1), tint: Palette.orange, lineWidth: 4)
                .frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(timer.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(timer.isPaused ? ink.muted : ink.strong)
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(timer.isPaused ? ink.strong.opacity(0x45 / 255) : ink.normal)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                Text(left.clockText)
                    .font(.system(size: 22, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(timer.isPaused ? ink.muted : ink.strong)
                    .lineLimit(1)
                    .fixedSize()
                buttons(timer, store: store, ink: ink)
            }
        }
        .frame(height: 40)
    }

    private func toggleTimer(_ timer: CountdownTimer, store: EverydayStore) {
        store.update { data in
            if let index = data.timers.firstIndex(where: { $0.id == timer.id }) {
                data.timers[index].togglePause(at: Date())
            }
        }
    }

    /// Pause or resume, and remove, as round buttons.
    @ViewBuilder
    private func buttons(_ timer: CountdownTimer, store: EverydayStore, ink: EverydayInk) -> some View {
        let toggle = timer.isPaused
            ? EverydayGlyph(
                name: "TimersPlay", width: 8.75, height: 10.5, box: 14, shift: CGSize(width: 0.875, height: 0),
                color: ink.strong
            )
            : EverydayGlyph(name: "TimersPause", width: 8.16667, height: 10.5, box: 14, color: ink.strong)
        EverydayRoundButton(glyph: toggle) {
            toggleTimer(timer, store: store)
        }
        .help(timer.isPaused ? loc("Resume") : loc("action.pause"))
        EverydayRoundButton(
            glyph: EverydayGlyph(name: "TimersXmark", width: 8.16667, height: 8.16667, box: 14, color: ink.strong)
        ) {
            store.update { $0.timers.removeAll { $0.id == timer.id } }
        }
        .help(loc("Remove"))
    }
}

/// A timer that ran out. It stays until it is dismissed.
struct FinishedTimerRow: View {
    let timer: FinishedTimer
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 20))
                .foregroundStyle(Palette.green)
                .frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(loc("Done")).font(.system(size: 15, weight: .semibold, design: .rounded))
                Text("\(timer.title) · \(timer.finishedAt.timeText)")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(loc("Dismiss"), action: dismiss).controlSize(.small)
        }
    }
}
