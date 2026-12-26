import GlassWorkCore
import SwiftUI

/// The Clipboard section of the main window: the history on the left, the details of the chosen entry on the right.
/// The newest entry is chosen when the section opens.
public struct ClipboardSection: View {
    private let store: ClipboardStore
    private let now: Date?
    @State private var searchState: ClipboardSearch
    @State private var query: String
    @State private var kind: ClipboardKind?
    @State private var selection: ClipboardEntry.ID?
    @FocusState private var searchFocused: Bool
    @State private var isConfirmingClear = false
    @Environment(\.panelActions) private var actions

    private static let rowHeight: CGFloat = 40
    private static let headingHeight: CGFloat = 22
    private static let gap: CGFloat = 4

    public init(
        store: ClipboardStore,
        now: Date? = nil,
        query: String = "",
        kind: ClipboardKind? = nil,
        selection: ClipboardEntry.ID? = nil
    ) {
        self.store = store
        _searchState = State(initialValue: ClipboardSearch(
            result: query.isEmpty && kind == nil ? store.searchResult : ClipboardSearchResult()
        ))
        self.now = now
        _query = State(initialValue: query)
        _kind = State(initialValue: kind)
        _selection = State(initialValue: selection)
    }

    private var matches: [ClipboardEntry] {
        searchState.result.entries
    }

    private var selected: ClipboardEntry? {
        selection.flatMap { searchState.result.byID[$0] } ?? matches.first
    }

    private var isPasteAllowed: Bool {
        store.settings.pasteOnClick && actions.isPasteAllowed()
    }

    public var body: some View {
        HStack(alignment: .top, spacing: 20) {
            column
                .frame(minWidth: 320, maxWidth: .infinity)
                .keyboardListNavigation(
                    searchField: true, capturesWindowKeys: searchFocused,
                    selection: Binding(
                        get: { (selection ?? matches.first?.id).map(AnyHashable.init) },
                        set: { selection = $0?.base as? ClipboardEntry.ID }
                    )
                )
            if let entry = selected {
                ClipboardCard(
                    entry: entry,
                    imageURL: store.imageURL(for: entry),
                    now: now ?? Date(),
                    canPaste: isPasteAllowed,
                    onUse: { actions.useClipboardEntry(entry, $0) },
                    onPin: { store.togglePin(entry) },
                    onDelete: { store.delete(entry) }
                )
                .padding(.top, 12)
            }
        }
        .task(id: ClipboardSearchRequest(query: query, kind: kind, revision: store.revision)) {
            await searchState.update(
                history: store.history,
                request: ClipboardSearchRequest(query: query, kind: kind, revision: store.revision),
                payloads: store.payloadMatcher
            )
        }
        // A chosen tab that goes away must not keep filtering.
        .onChange(of: store.settings.ignoredKinds) {
            if let kind, !store.settings.saves(kind) { self.kind = nil }
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .mainHeaderAccessory {
            HStack(spacing: 8) {
                Button(store.settings.isRecording ? loc("action.pause") : loc("Turn on history")) {
                    actions.updateSettings { $0.clipboard.isRecording.toggle() }
                }
                Menu {
                    if !store.searchResult.recent.isEmpty {
                        Button(loc("Clear all"), role: .destructive) { isConfirmingClear = true }
                    }
                    Button(loc("Settings…")) { actions.openSettings(.clipboard) }
                } label: {
                    Label(loc("More"), systemImage: "ellipsis.circle")
                }
                .menuStyle(.button)
                .fixedSize()
            }
        }
        .confirmationDialog(loc("Clear the history?"), isPresented: $isConfirmingClear) {
            Button(loc("Clear all"), role: .destructive) { store.clearAll() }
            Button(loc("Cancel"), role: .cancel) {}
        } message: {
            Text(loc("Pinned items stay."))
        }
    }

    // MARK: Left column

    private var column: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            let isOffAndEmpty = !store.settings.isRecording && store.history.entries.isEmpty
            if !isOffAndEmpty {
                ClipboardBanners(store: store)
            }
            if isOffAndEmpty {
                ClipboardOffState()
            } else if store.history.entries.isEmpty {
                PanelEmptyState(
                    symbol: "list.clipboard",
                    title: loc("Nothing copied yet"),
                    message: loc(
                        "Copy text, a link, an image or a file and it appears here. Passwords are never saved."
                    )
                ) {
                    Text(loc("Keeps up to 500 items for \(store.settings.retentionDays) days"))
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
            } else {
                search
                chips
                list
                footer
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 12)
    }

    private var header: some View {
        HStack(spacing: 6) {
            ClipboardGlyph(kind: .module, box: 16 * 18 / 28, color: .white)
                .frame(width: 18, height: 18)
                .background(Palette.teal, in: .rect(cornerRadius: 4.5))
            Text(loc("Clipboard").uppercased())
                .font(.system(size: 11, weight: .semibold))
                .tracking(0.44)
                .foregroundStyle(Palette.teal.asText)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(subtitle).font(.system(size: 11)).foregroundStyle(SetupStyle.note)
        }
        .padding(.horizontal, 6)
    }

    private var subtitle: String {
        let total = store.history.entries.count
        return !query.isEmpty || kind != nil ? loc("\(matches.count) of \(total)") : loc("\(total) items")
    }

    private var search: some View {
        HStack(spacing: 6) {
            ClipboardGlyph(kind: .search, box: 14).opacity(0.5)
            TextField("", text: $query, prompt: Text(loc("Search")).foregroundStyle(.primary.opacity(0.35)))
                .textFieldStyle(.plain)
                .focused($searchFocused)
                .font(.system(size: 13))
        }
        .padding(.horizontal, 10)
        .frame(height: 28)
        .background(SetupStyle.field, in: .rect(cornerRadius: 8))
        .padding(.horizontal, 6)
    }

    private var chips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                chip(loc("All"), nil)
                ForEach(ClipboardKind.allCases.filter(store.settings.saves), id: \.self) { chip($0.filterTitle, $0) }
            }
            .padding(.horizontal, 6)
        }
        .frame(maxWidth: .infinity)
        .fixedSize(horizontal: false, vertical: true)
        .scrollIndicators(.automatic)
    }

    private func chip(_ title: String, _ value: ClipboardKind?) -> some View {
        let isOn = kind == value
        return Button {
            kind = value
        } label: {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(isOn ? Color.white : Color.primary.opacity(0.75))
                .padding(.horizontal, 9)
                .padding(.top, 5)
                .padding(.bottom, 6)
                .background(isOn ? SetupStyle.selection : SetupStyle.field, in: .rect(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var list: some View {
        if matches.isEmpty {
            Text(loc("No matches"))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Self.gap) {
                    section(loc("Pinned"), searchState.result.pinned, numbered: false)
                    section(loc("Recent"), searchState.result.recent, numbered: true)
                }
            }
            .scrollIndicators(.never)
            .frame(maxHeight: listHeight)
        }
    }

    private var listHeight: CGFloat {
        let headings = CGFloat(searchState.result.sectionCount)
        let items = CGFloat(matches.count) + headings
        return CGFloat(matches.count) * Self.rowHeight + headings * Self.headingHeight + (items - 1) * Self.gap
    }

    @ViewBuilder
    private func section(_ title: String, _ entries: [ClipboardEntry], numbered: Bool) -> some View {
        if !entries.isEmpty {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.4)
                .foregroundStyle(SetupStyle.note)
                .padding(.leading, 6)
                .padding(.top, 6)
                .padding(.bottom, 2)
            KeyboardNavigationRows(Array(entries.enumerated()), id: \.element.id, activate: { _, entry in
                actions.useClipboardEntry(entry, NSEvent.modifierFlags.contains(.option))
            }) { index, entry in
                ClipboardListRow(
                    entry: entry,
                    imageURL: store.thumbnailURL(for: entry),
                    query: query,
                    shortcut: numbered && index < 9 ? index + 1 : nil,
                    isSelected: selected?.id == entry.id,
                    now: now ?? Date(),
                    onSelect: { selection = entry.id },
                    onUse: { actions.useClipboardEntry(entry, $0) },
                    onPin: { store.togglePin(entry) },
                    onDelete: { store.delete(entry) }
                )
            }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 10) {
            Rectangle().fill(SetupStyle.control).frame(height: 1)
            HStack(alignment: .top, spacing: 8) {
                Text(hint)
                    .foregroundStyle(SetupStyle.note)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if !store.searchResult.recent.isEmpty {
                    Button(loc("Clear all")) { isConfirmingClear = true }
                        .buttonStyle(.plain)
                        .fontWeight(.medium)
                        .foregroundStyle(Palette.red.asText)
                }
            }
            .font(.system(size: 11))
        }
        .padding(.horizontal, 6)
    }

    private var hint: String {
        guard isPasteAllowed else { return loc("Double-click to copy") }
        return store.settings.pastesPlainByDefault
            ? loc("Double-click to paste plain text · ⌥ keeps formatting")
            : loc("Double-click to paste · ⌥ pastes plain text")
    }
}

/// One entry of the list. A click chooses it, a double click uses it, and the buttons on hover pin or delete it.
private struct ClipboardListRow: View {
    let entry: ClipboardEntry
    let imageURL: URL?
    let query: String
    let shortcut: Int?
    let isSelected: Bool
    @State private var isHovered = false
    let now: Date
    let onSelect: () -> Void
    let onUse: (Bool) -> Void
    let onPin: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            ClipboardTile(entry: entry, imageURL: imageURL, isSelected: isSelected)
            VStack(alignment: .leading, spacing: 1) {
                Text(clipboardHighlighted(title, query: query))
                    .font(entry.kind == .color ? .system(size: 12, weight: .medium, design: .monospaced) : .system(
                        size: 13,
                        weight: .medium
                    ))
                    .foregroundStyle(isSelected ? Color.white : Color.primary)
                    .lineLimit(1)
                Text(clipboardCaption(entry, now: now))
                    .font(.system(size: 11))
                    .foregroundStyle(isSelected ? Color.white : SetupStyle.note)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing
        }
        .padding(.leading, 6)
        .padding(.trailing, 8)
        .frame(height: 40)
        .background(background, in: .rect(cornerRadius: 8))
        .contentShape(.rect)
        .onHover { inside in if isHovered != inside { isHovered = inside } }
        .onTapGesture(count: 2) { onUse(NSEvent.modifierFlags.contains(.option)) }
        .onTapGesture(perform: onSelect)
        .background {
            // ⌘1 to ⌘9 use the entry whatever is chosen.
            Button("") { onUse(NSEvent.modifierFlags.contains(.option)) }
                .modifier(NumberShortcut(number: shortcut))
                .opacity(0)
                .allowsHitTesting(false)
        }
    }

    private var background: Color {
        isSelected ? SetupStyle.selection : isHovered ? .white.opacity(0.08) : .clear
    }

    private var title: String {
        entry.kind == .image ? loc("Image · \(entry.title)") : entry.title
    }

    private var trailing: some View {
        HStack(spacing: 6) {
            if isHovered {
                Button(action: onPin) {
                    ClipboardGlyph(kind: .pin, box: 14, color: isSelected ? .white : .primary.opacity(0.6))
                }
                .buttonStyle(.plain)
                .help(entry.isPinned ? loc("Unpin") : loc("Pin"))
                Button(action: onDelete) {
                    // Same 14 pt square as the pin glyph beside it, so both centre on the row.
                    Image(systemName: "trash").font(.system(size: 11)).frame(width: 14, height: 14)
                }
                .buttonStyle(.plain)
                .foregroundStyle(isSelected ? Color.white : Color.primary.opacity(0.6))
                .help(loc("Delete"))
            } else {
                if entry.isPinned {
                    ClipboardGlyph(kind: .pin, box: 14, color: Palette.yellow)
                }
                if let shortcut {
                    Text("⌘\(shortcut)")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(isSelected ? Color.white : Color.primary.opacity(0.35))
                }
            }
        }
    }
}
