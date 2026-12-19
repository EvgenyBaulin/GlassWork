import AppKit
import GlassWorkCore
import SwiftUI

/// The Emoji card of the Dock: search by name, or pick from the ones used last. A click copies; Option pastes.
struct EmojiPanel: View {
    @Environment(\.panelActions) private var actions
    @State private var query = ""
    @State private var flash = CopiedFlash()

    var body: some View {
        EmojiCard(
            query: $query,
            recent: EmojiCatalog.recent(options: actions.moduleOptions(.emoji)),
            results: EmojiCatalog.search(query),
            copied: flash.isShowing,
            onPick: pick
        )
    }

    private func pick(_ emoji: String, paste: Bool) {
        DockPasteboard.copy(emoji)
        flash.show()
        actions.updateState { settings in
            settings.update(.emoji) { $0.options = EmojiCatalog.pushed(emoji, options: $0.options) }
        }
        guard paste else { return }
        let entry = ClipboardEntry(
            kind: .text,
            text: emoji,
            byteCount: emoji.utf8.count,
            appName: nil,
            date: Date(),
            fingerprint: emoji
        )
        actions.useClipboardEntry(entry, true)
    }
}

struct EmojiCard: View {
    @Binding var query: String
    let recent: [String]
    let results: [EmojiEntry]
    var copied = false
    var onPick: (String, Bool) -> Void = { _, _ in }

    private var isSearching: Bool {
        !query.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private var caption: String {
        if copied {
            loc("Copied")
        } else if isSearching {
            loc("Results · click copies, ⌥-click pastes")
        } else {
            loc("Recent · click copies, ⌥-click pastes")
        }
    }

    var body: some View {
        DockUtilityCard(module: .emoji, height: 226) {
            DockSearchField(text: $query, prompt: loc("Search emoji")).placed(15, 49)
            if isSearching, results.isEmpty {
                Text(loc("No emoji found"))
                    .font(.system(size: 12))
                    .foregroundStyle(DockUtilityInk.secondary)
                    .placed(15, 99)
            } else {
                let shown = isSearching ? results.map(\.character) : recent
                ForEach(Array(shown.prefix(16).enumerated()), id: \.offset) { index, emoji in
                    Button {
                        onPick(emoji, NSEvent.modifierFlags.contains(.option))
                    } label: {
                        Text(emoji)
                            .font(.system(size: 24))
                            .frame(width: 36, height: 36)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .keyboardNavigationItem(emoji, activate: { onPick(emoji, NSEvent.modifierFlags.contains(.option)) })
                    .placed(12 + 36 * Double(index % 8), 87 + 40 * Double(index / 8))
                }
            }
            DockCardCaption(text: caption).placed(15, 179)
        }
    }
}
