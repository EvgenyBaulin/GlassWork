import GlassWorkCore
import SwiftUI

/// The Dictionary card of the Dock: a word, and what the dictionaries on this Mac say about it.
struct DictionaryPanel: View {
    @Environment(\.panelActions) private var actions
    @State private var word = ""
    @State private var result = DictionaryCardResult.empty

    var body: some View {
        DictionaryCard(
            word: $word,
            result: result,
            onOpen: {
                if let url = DictionaryCardLookup.openURL(for: word) {
                    actions.openURL(url)
                }
            }
        )
        .task(id: word) {
            let asked = word
            // Waits for a pause in typing, and reads off the main thread.
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            result = await Task.detached { DictionaryCardLookup.look(up: asked) }.value
        }
    }
}

struct DictionaryCard: View {
    @Binding var word: String
    let result: DictionaryCardResult
    var onOpen: () -> Void = {}

    var body: some View {
        DockUtilityCard(module: .dictionary, height: 206) {
            DockSearchField(text: $word, prompt: loc("Look up a word")).placed(15, 49)
            switch result {
            case .empty:
                Text(loc("Type a word to look it up"))
                    .font(.system(size: 13))
                    .foregroundStyle(DockUtilityInk.secondary)
                    .placed(15, 99)
                DockCardCaption(text: loc("Uses the dictionaries installed on this Mac")).placed(15, 179)
            case let .found(entry):
                found(entry)
                openLink
            case let .notFound(text):
                Text(loc("No definition found for “\(text)”"))
                    .font(.system(size: 13))
                    .lineLimit(2)
                    .frame(width: 288, alignment: .leading)
                    .placed(15, 91)
                Text(loc("Check the spelling, or search for it in Dictionary"))
                    .font(.system(size: 12))
                    .foregroundStyle(DockUtilityInk.secondary)
                    .lineLimit(2)
                    .frame(width: 288, alignment: .leading)
                    .placed(15, 129)
                openLink
            }
        }
    }

    private var openLink: some View {
        Button(action: onOpen) {
            Text(loc("Open in Dictionary"))
                .font(.system(size: 11))
                .foregroundStyle(DockUtilityInk.secondary)
                .lineLimit(1)
                .frame(width: 130, alignment: .trailing)
        }
        .buttonStyle(.plain)
        .placed(173, 20)
    }

    private func found(_ entry: DictionaryCardEntry) -> some View {
        let details = [entry.pronunciation.map { "/\($0)/" }, entry.partOfSpeech].compactMap(\.self)
        return ZStack(alignment: .topLeading) {
            Text(entry.headword)
                .font(.system(size: 18, weight: .semibold))
                .lineLimit(1)
                .frame(width: 288, alignment: .leading)
                .placed(15, 91)
            if !details.isEmpty {
                Text(details.joined(separator: " · "))
                    .font(.system(size: 12))
                    .foregroundStyle(DockUtilityInk.secondary)
                    .lineLimit(1)
                    .frame(width: 288, alignment: .leading)
                    .placed(15, 117)
            }
            Text(entry.text)
                .font(.system(size: 13))
                .lineLimit(3)
                .frame(width: 288, alignment: .leading)
                .placed(15, details.isEmpty ? 117 : 139)
        }
    }
}
