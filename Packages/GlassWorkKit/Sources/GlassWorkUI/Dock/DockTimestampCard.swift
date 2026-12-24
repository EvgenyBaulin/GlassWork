import GlassWorkCore
import SwiftUI

/// The Timestamp card of the Dock: the time now as Unix seconds, milliseconds, ISO 8601 and local time, or
/// whatever is typed or pasted in the same four forms. A click on a value copies it.
struct TimestampPanel: View {
    @Environment(\.panelActions) private var actions
    @Environment(\.windowIsVisible) private var isVisible
    @State private var text = ""
    @State private var flash = CopiedFlash()

    var body: some View {
        // The clock runs only while the card is on screen, and stands still once something is typed.
        TimelineView(VisibleTimelineSchedule(isVisible: isVisible, interval: text.isEmpty ? 1 : 3600)) { context in
            let typed = TimestampTool.parse(text)
            TimestampCard(
                text: $text,
                date: typed ?? context.date,
                isLive: text.isEmpty,
                isInvalid: !text.trimmingCharacters(in: .whitespaces).isEmpty && typed == nil,
                copied: flash.isShowing,
                onCopy: { value in
                    DockPasteboard.copy(value)
                    flash.show()
                }
            )
        }
        .task {
            // Only looks where macOS already allows it: asking for access is left to the switch in Settings.
            guard text.isEmpty, actions.isPasteAllowed(), let pasted = DockPasteboard.text(),
                  TimestampTool.parse(pasted) != nil
            else { return }
            text = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
}

struct TimestampCard: View {
    @Binding var text: String
    let date: Date
    var isLive = true
    var isInvalid = false
    var copied = false
    var timeZone: TimeZone = .current
    var locale: Locale = .current
    var onCopy: (String) -> Void = { _ in }

    var body: some View {
        let rows = TimestampRows(date, timeZone: timeZone, locale: locale)
        DockUtilityCard(module: .timestamp, height: 216) {
            if isLive {
                DevHeaderNote(text: loc("Live"), tint: DockUtilityInk.tertiary)
            } else {
                Button { text = "" } label: {
                    Text(loc("Now"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Palette.indigo)
                        .frame(width: 288, alignment: .trailing)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .placed(15, 20)
            }
            row(loc("Unix"), rows.unix, y: 53, mono: true)
            row(loc("Milliseconds"), rows.milliseconds, y: 77, mono: true)
            row("ISO 8601", rows.iso, y: 101, mono: true)
            row(loc("Local"), rows.local, y: 125, mono: false)
            field
            Text(hint)
                .font(.system(size: 11))
                .foregroundStyle(isInvalid ? Palette.red.asText : DockUtilityInk.tertiary)
                .lineLimit(1)
                .placed(15, 195)
        }
    }

    private var hint: String {
        if isInvalid { return loc("Not a timestamp or a date") }
        return copied ? loc("Copied") : loc("Click a value to copy it")
    }

    private func row(_ label: String, _ value: String, y: Double, mono: Bool) -> some View {
        Button { onCopy(value) } label: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(label)
                    .font(.system(size: 12))
                    .foregroundStyle(DockUtilityInk.secondary)
                Spacer(minLength: 0)
                Text(value)
                    .font(mono ? .system(size: 12, weight: .medium, design: .monospaced) : .system(
                        size: 12,
                        weight: .medium
                    ))
                    .foregroundStyle(DockUtilityInk.strong)
                    .lineLimit(1)
            }
            .frame(width: 288, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .placed(15, y)
    }

    private var field: some View {
        HStack(spacing: 6) {
            Image("ClipboardSearch", bundle: .module)
                .renderingMode(.template)
                .resizable()
                .frame(width: 10.5, height: 10.5)
                .padding(1.75)
                .frame(width: 14, height: 14)
                .opacity(0.55)
            TextField(
                "",
                text: $text,
                prompt: Text(loc("Paste a timestamp or date…")).font(.system(size: 12))
                    .foregroundStyle(DockUtilityInk.tertiary)
            )
            .textFieldStyle(.plain)
            .font(.system(size: 12))
        }
        .padding(.horizontal, 8)
        .frame(width: 288, height: 28, alignment: .leading)
        .background(DockUtilityInk.field, in: .rect(cornerRadius: 10))
        .placed(15, 159)
    }
}
