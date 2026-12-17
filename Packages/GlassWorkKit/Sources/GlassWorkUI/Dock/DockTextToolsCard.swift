import GlassWorkCore
import SwiftUI

/// The Text Tools card of the Dock: a text, what to do to it, and the result, which is copied.
struct TextToolsPanel: View {
    @Environment(\.panelActions) private var actions
    @State private var text = ""
    @State private var flash = CopiedFlash()

    private var transform: TextTransform {
        TextTransform(options: actions.moduleOptions(.textTools))
    }

    var body: some View {
        TextToolsCard(
            text: $text,
            transform: transform,
            copied: flash.isShowing,
            onSelect: { new in
                actions.updateState { settings in
                    settings.update(.textTools) { new.write(to: &$0.options) }
                }
                guard !text.isEmpty else { return }
                DockPasteboard.copy(new.apply(to: text))
                flash.show()
            }
        )
        .task {
            // Only looks where macOS already allows it: asking for access is left to the switch in Settings.
            guard text.isEmpty, actions.isPasteAllowed(), let pasted = DockPasteboard.text() else { return }
            text = pasted
        }
    }
}

struct TextToolsCard: View {
    @Binding var text: String
    let transform: TextTransform
    var copied = false
    var onSelect: (TextTransform) -> Void = { _ in }

    static func name(_ transform: TextTransform) -> String {
        switch transform {
        case .uppercase: "UPPERCASE"
        case .lowercase: "lowercase"
        case .titleCase: "Title Case"
        case .camelCase: "camelCase"
        case .snakeCase: "snake_case"
        case .trim: loc("Trim")
        }
    }

    static func summary(_ stats: TextStats) -> String {
        let characters = stats.characters == 1 ? loc("1 char") : loc("\(stats.characters) chars")
        let words = stats.words == 1 ? loc("1 word") : loc("\(stats.words) words")
        return "\(characters) · \(words)"
    }

    var body: some View {
        let result = transform.apply(to: text)
        let stats = TextStats(result)
        DockUtilityCard(module: .textTools, height: 236) {
            TextField(
                "",
                text: $text,
                prompt: Text(loc("Type or paste text")).font(.system(size: 14)).foregroundStyle(DockUtilityInk.tertiary)
            )
            .textFieldStyle(.plain)
            .font(.system(size: 14))
            .padding(.horizontal, 12)
            .frame(width: 288, height: 40, alignment: .leading)
            .background(DockUtilityInk.field, in: .rect(cornerRadius: 10))
            .placed(15, 51)
            HStack(spacing: 12) { chips(Array(TextTransform.allCases.prefix(3))) }.placed(15, 103)
            HStack(spacing: 7) { chips(Array(TextTransform.allCases.suffix(3))) }.placed(15, 133)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(result)
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 0)
                Text(Self.summary(stats))
                    .font(.system(size: 12))
                    .foregroundStyle(DockUtilityInk.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize()
            }
            .frame(width: 288, alignment: .leading)
            .placed(15, 173)
            Text(copied ? loc("Copied") : loc("Applies to the clipboard; result is copied"))
                .font(.system(size: 11))
                .foregroundStyle(DockUtilityInk.tertiary)
                .placed(15, 205)
        }
    }

    private func chips(_ transforms: [TextTransform]) -> some View {
        ForEach(transforms, id: \.self) { chip in
            let isSelected = chip == transform
            Button { onSelect(chip) } label: {
                Text(Self.name(chip))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(isSelected ? Color.white : DockUtilityInk.soft)
                    .padding(.horizontal, 8)
                    .frame(height: 22)
                    .background(isSelected ? Palette.purple : DockUtilityInk.chip, in: .capsule)
                    .contentShape(.capsule)
            }
            .buttonStyle(.plain)
        }
    }
}
