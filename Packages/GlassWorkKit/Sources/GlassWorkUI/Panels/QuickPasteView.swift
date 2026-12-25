import GlassWorkCore
import SwiftUI

/// Compact history opened by its shortcut: type to filter, arrows and Return or a shortcut to use an entry.
public struct QuickPasteView: View {
    private let store: ClipboardStore
    private let now: Date?
    private let onUse: (ClipboardEntry) -> Void
    private let onCancel: () -> Void
    @State private var query = ""
    @State private var searchState: ClipboardSearch
    @FocusState private var isFocused: Bool

    private static let limit = 9

    public init(
        store: ClipboardStore,
        now: Date? = nil,
        onUse: @escaping (ClipboardEntry) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.store = store
        _searchState = State(initialValue: ClipboardSearch(result: store.searchResult))
        self.now = now
        self.onUse = onUse
        self.onCancel = onCancel
    }

    private var entries: [ClipboardEntry] {
        Array(searchState.result.entries.prefix(Self.limit))
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField(loc("Type to filter…"), text: $query)
                .textFieldStyle(.roundedBorder)
                .focused($isFocused)
                .onExitCommand(perform: onCancel)
            if entries.isEmpty {
                Text(store.history.entries.isEmpty ? loc("Nothing copied yet") : loc("No matches"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
            }
            KeyboardNavigationRows(
                Array(entries.enumerated()),
                id: \.element.id,
                activate: { onUse($0.element) }
            ) { index, entry in
                row(entry, index: index)
            }
            Text(loc("↑↓ select · ↩ paste · ⌘1–9 · esc"))
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity)
        }
        .padding(10)
        .frame(width: 300)
        .keyboardListNavigation(searchField: true, initialIndex: 0, onEscape: onCancel)
        .onAppear { isFocused = true }
        .task(id: ClipboardSearchRequest(query: query, kind: nil, revision: store.revision)) {
            await searchState.update(
                history: store.history,
                request: ClipboardSearchRequest(query: query, kind: nil, revision: store.revision),
                payloads: store.payloadMatcher
            )
        }
    }

    private func row(_ entry: ClipboardEntry, index: Int) -> some View {
        Button {
            onUse(entry)
        } label: {
            HStack(spacing: 8) {
                ClipboardIcon(entry: entry, imageURL: store.thumbnailURL(for: entry))
                VStack(alignment: .leading, spacing: 1) {
                    Text(entry.kind == .image ? loc("Image · \(entry.title)") : entry.title)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                    Text(clipboardCaption(entry, now: now ?? Date()))
                        .font(.system(size: 11))
                        .opacity(0.7)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Text("⌘\(index + 1)").font(.system(size: 11)).opacity(0.6)
            }
            .padding(5)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .modifier(NumberShortcut(number: index + 1))
    }
}
