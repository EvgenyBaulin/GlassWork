import AppKit
import GlassWorkCore
import ImageIO
import SwiftUI

extension ClipboardKind {
    var filterTitle: String {
        switch self {
        case .text: loc("Text")
        case .link: loc("Links")
        case .image: loc("Images")
        case .file: loc("Files")
        case .color: loc("Colours")
        }
    }

    var symbol: String {
        switch self {
        case .text: "textformat"
        case .link: "link"
        case .image: "photo"
        case .file: "doc"
        case .color: "paintpalette"
        }
    }
}

/// Square at the start of a row: an image, a color swatch or a type glyph.
struct ClipboardIcon: View {
    let entry: ClipboardEntry
    let imageURL: URL?
    var isSelected = false
    @State private var thumbnail: CGImage?

    var body: some View {
        Group {
            if let thumbnail {
                Image(decorative: thumbnail, scale: 1).resizable().scaledToFill()
            } else if entry.kind == .color, let color = Color(hexText: entry.text) {
                color
            } else {
                Image(systemName: entry.kind.symbol)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(glyphColor)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.white.opacity(0.08))
            }
        }
        .frame(width: 28, height: 28)
        .clipShape(.rect(cornerRadius: 7))
        .task(id: imageURL) { thumbnail = await Self.load(imageURL, size: 56) }
    }

    private var glyphColor: Color {
        if isSelected {
            return .white
        }
        return entry.kind == .link ? Palette.blue : .secondary
    }

    /// Reads only a small version, so a long list of screenshots stays cheap.
    static func load(_ url: URL?, size: Int) async -> CGImage? {
        guard let url else { return nil }
        // A new capture may still be finishing its atomic disk transaction.
        for attempt in 0 ..< 4 {
            if Task.isCancelled { return nil }
            if let image = await ClipboardThumbnails.shared.load(url, size: size) { return image }
            if attempt < 3 {
                do { try await Task.sleep(for: .milliseconds(40)) } catch { return nil }
            }
        }
        return nil
    }
}

extension Color {
    /// Reads `#RGB`, `#RRGGBB` and `#RRGGBBAA`.
    init?(hexText: String) {
        var digits = String(hexText.trimmingCharacters(in: .whitespacesAndNewlines).dropFirst())
        if digits.count == 3 {
            digits = digits.map { "\($0)\($0)" }.joined()
        }
        guard digits.count == 6 || digits.count == 8, let value = UInt64(digits, radix: 16) else { return nil }
        let shift = digits.count == 8 ? 8 : 0
        self.init(
            red: Double((value >> (16 + shift)) & 0xFF) / 255,
            green: Double((value >> (8 + shift)) & 0xFF) / 255,
            blue: Double((value >> shift) & 0xFF) / 255,
            opacity: digits.count == 8 ? Double(value & 0xFF) / 255 : 1
        )
    }
}

/// Second line of a row: where it came from, when, and how big for images and files.
func clipboardCaption(_ entry: ClipboardEntry, now: Date) -> String {
    let formatter = RelativeDateTimeFormatter()
    formatter.unitsStyle = .short
    var parts = [entry.appName, formatter.localizedString(for: entry.date, relativeTo: now)].compactMap(\.self)
    if entry.kind == .image {
        parts.append(Format.bytes(Double(entry.byteCount), style: .precise))
    }
    return parts.joined(separator: " · ")
}

/// The title with what was searched for marked, as in the design.
func clipboardHighlighted(_ text: String, query: String) -> AttributedString {
    var result = AttributedString(text)
    guard !query.isEmpty else { return result }
    var start = result.startIndex
    while let range = result[start...].range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) {
        result[range].backgroundColor = Palette.orange.opacity(0.45)
        start = range.upperBound
    }
    return result
}

/// One entry. Click uses it, and the buttons on hover pin or delete it.
struct ClipboardRow: View {
    let entry: ClipboardEntry
    let imageURL: URL?
    var query = ""
    var shortcut: Int?
    var isHovered = false
    let now: Date
    let onUse: (Bool) -> Void
    let onPin: () -> Void
    let onDelete: () -> Void

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let ink = EverydayInk(scheme: scheme)
        HStack(spacing: 6) {
            Button {
                onUse(NSEvent.modifierFlags.contains(.option))
            } label: {
                label
            }
            .buttonStyle(.plain)
            .modifier(NumberShortcut(number: shortcut))
            trailing
        }
        .padding(.horizontal, 6)
        .padding(.top, 5)
        .padding(.bottom, 4)
        .background(isHovered ? ink.strong.opacity(0x17 / 255) : .clear, in: .rect(cornerRadius: 8))
    }

    private var label: some View {
        let ink = EverydayInk(scheme: scheme)
        return HStack(spacing: 8) {
            ClipboardPanelTile(entry: entry, imageURL: imageURL)
            VStack(alignment: .leading, spacing: 2) {
                Text(clipboardHighlighted(title, query: query))
                    .font(entry.kind == .color ? .system(size: 12, weight: .medium, design: .monospaced) : .system(
                        size: 13,
                        weight: .medium
                    ))
                    .foregroundStyle(ink.strong)
                    .lineLimit(1)
                Text(clipboardPanelCaption(entry, now: now))
                    .font(.system(size: 11))
                    .foregroundStyle(ink.caption)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .contentShape(.rect)
    }

    private var title: String {
        entry.kind == .image ? loc("Image · \(entry.title)") : entry.title
    }

    @ViewBuilder
    private var trailing: some View {
        let ink = EverydayInk(scheme: scheme)
        if isHovered {
            Button(action: onPin) {
                ClipboardGlyph(kind: .pin, box: 14, color: entry.isPinned ? Palette.orange : ink.strong.opacity(0.6))
            }
            .buttonStyle(.plain)
            .help(entry.isPinned ? loc("Unpin") : loc("Pin"))
            Button(action: onDelete) {
                EverydayGlyph(
                    name: "ClipboardTrash", width: 11.6667, height: 11.0833, box: 14,
                    shift: CGSize(width: 0, height: 0.2917), color: ink.strong
                )
            }
            .buttonStyle(.plain)
            .help(loc("Delete"))
        } else if entry.isPinned {
            ClipboardGlyph(kind: .pin, box: 14, color: Palette.orange)
        } else if let shortcut {
            Text("⌘\(shortcut)").font(.system(size: 11, weight: .medium)).foregroundStyle(ink.faint)
        }
    }
}

/// ⌘1 to ⌘9 use the first recent entries.
struct NumberShortcut: ViewModifier {
    let number: Int?

    func body(content: Content) -> some View {
        if let number, let digit = "\(number)".first {
            content.keyboardShortcut(KeyEquivalent(digit), modifiers: .command)
        } else {
            content
        }
    }
}

/// What stops the history from filling: it is off, macOS denied the pasteboard, or pasting is not allowed yet.
struct ClipboardBanners: View {
    let store: ClipboardStore
    @Environment(\.panelActions) private var actions

    var body: some View {
        if !store.settings.isRecording {
            recordingOff
        }
        if store.isAccessDenied {
            PanelBanner(
                symbol: "hand.raised",
                title: loc("Pasteboard access is denied"),
                message: loc("Allow GlassWork in System Settings to keep a history.")
            )
        }
        if store.settings.pasteOnClick, !actions.isPasteAllowed() {
            PanelBanner(
                symbol: "lock",
                title: loc("Allow pasting"),
                message: loc("GlassWork needs Accessibility to paste. Until then, a click only copies."),
                actionTitle: loc("Settings…"),
                action: { actions.openSettings(.clipboard) }
            )
        }
    }

    /// The first read makes macOS show its pasteboard alert, so it waits for this button.
    private var recordingOff: some View {
        PanelBanner(
            symbol: "pause.circle",
            tint: Palette.teal,
            title: loc("History is off"),
            message: loc("macOS will ask to allow pasteboard access. Passwords are never saved."),
            actionTitle: loc("Start"),
            action: { actions.updateSettings { $0.clipboard.isRecording = true } }
        )
    }
}

/// The history: search, type filter, pinned entries first, then the rest, newest on top.
struct ClipboardPanel: View {
    let store: ClipboardStore
    var now: Date?
    @State private var searchState: ClipboardSearch
    @State private var query = ""
    @State private var kind: ClipboardKind?
    @State private var hovered: ClipboardEntry.ID?
    @State private var isConfirmingClear = false
    @Environment(\.panelActions) private var actions
    @Environment(\.colorScheme) private var scheme

    private static let rowHeight: CGFloat = 44
    private static let headerHeight: CGFloat = 21
    private static let listLimit: CGFloat = 330

    init(store: ClipboardStore, now: Date? = nil) {
        self.store = store
        self.now = now
        _searchState = State(initialValue: ClipboardSearch(result: store.searchResult))
    }

    private var matches: [ClipboardEntry] {
        searchState.result.entries
    }

    private var isFiltering: Bool {
        !query.isEmpty || kind != nil
    }

    var body: some View {
        PanelFrame(
            module: .clipboard,
            subtitle: subtitle,
            footerTitle: store.searchResult.recent.isEmpty ? nil : loc("Clear all"),
            footerAction: { isConfirmingClear = true }
        ) {
            ClipboardBanners(store: store)
            if store.history.entries.isEmpty {
                empty
            } else {
                filters
                list
                Text(hint).font(.system(size: 11)).foregroundStyle(EverydayInk(scheme: scheme).caption)
            }
        }
        .task(id: ClipboardSearchRequest(query: query, kind: kind, revision: store.revision)) {
            await searchState.update(
                history: store.history,
                request: ClipboardSearchRequest(query: query, kind: kind, revision: store.revision)
            )
        }
        .confirmationDialog(loc("Clear the history?"), isPresented: $isConfirmingClear) {
            Button(loc("Clear all"), role: .destructive) { store.clearAll() }
            Button(loc("Cancel"), role: .cancel) {}
        } message: {
            Text(loc("Pinned items stay."))
        }
    }

    private var subtitle: String {
        let total = store.history.entries.count
        return isFiltering ? loc("\(matches.count) of \(total)") : loc("\(total) items")
    }

    private var hint: String {
        store.settings.pasteOnClick && actions.isPasteAllowed()
            ? (store.settings.pastesPlainByDefault
                ? loc("Click to paste plain text · ⌥-click keeps formatting")
                : loc("Click to paste · ⌥-click pastes plain text"))
            : loc("Click to copy")
    }

    private var empty: some View {
        PanelEmptyState(
            symbol: "list.clipboard",
            title: loc("Nothing copied yet"),
            message: loc("Copy text, a link, an image or a file and it appears here. Passwords are never saved.")
        ) {
            Text(loc("Keeps up to 500 items for \(store.settings.retentionDays) days"))
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
        }
    }

    private var filters: some View {
        let ink = EverydayInk(scheme: scheme)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                ClipboardGlyph(kind: .search, box: 14, color: ink.strong).opacity(0.55)
                TextField("", text: $query, prompt: Text(loc("Search")).foregroundStyle(ink.caption))
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
            }
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(ink.fill, in: .rect(cornerRadius: 10))
            // The system font is a little wider than the design's, so the chips tighten rather than cut a title.
            ViewThatFits(in: .horizontal) {
                chips(padding: 9)
                chips(padding: 7)
                chips(padding: 5)
            }
        }
    }

    private func chips(padding: CGFloat) -> some View {
        HStack(spacing: 6) {
            chip(loc("All"), nil, padding: padding)
            ForEach(ClipboardKind.allCases, id: \.self) { chip($0.filterTitle, $0, padding: padding) }
        }
        .fixedSize()
    }

    private func chip(_ title: String, _ value: ClipboardKind?, padding: CGFloat) -> some View {
        let ink = EverydayInk(scheme: scheme)
        return Button {
            kind = value
        } label: {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
                .padding(.horizontal, padding)
                .frame(height: 24)
                .background(kind == value ? Palette.blue : ink.fill, in: Capsule())
                .foregroundStyle(kind == value ? Color.white : ink.strong.opacity(0xBF / 255))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var list: some View {
        let entries = matches
        if entries.isEmpty {
            Text(loc("No matches")).font(.system(size: 12)).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity).padding(.vertical, 20)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    section(loc("Pinned"), searchState.result.pinned, numbered: false)
                    section(loc("Recent"), searchState.result.recent, numbered: true)
                }
            }
            .frame(height: min(listHeight(entries), Self.listLimit))
            // Rows light up 6 pt beyond the text column, as in the design.
            .padding(.horizontal, -6)
            .overlay(alignment: .bottom) { preview }
        }
    }

    private func listHeight(_ entries: [ClipboardEntry]) -> CGFloat {
        let sections = searchState.result.sectionCount
        return CGFloat(entries.count) * Self.rowHeight + CGFloat(sections) * Self.headerHeight
    }

    @ViewBuilder
    private func section(_ title: String, _ entries: [ClipboardEntry], numbered: Bool) -> some View {
        if !entries.isEmpty {
            EverydayCaps(title: title).padding(.top, 4).padding(.leading, 6)
            ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                ClipboardRow(
                    entry: entry,
                    imageURL: store.thumbnailURL(for: entry),
                    query: query,
                    shortcut: numbered && index < 9 ? index + 1 : nil,
                    isHovered: hovered == entry.id,
                    now: now ?? Date(),
                    onUse: { actions.useClipboardEntry(entry, $0) },
                    onPin: { store.togglePin(entry) },
                    onDelete: { store.delete(entry) }
                )
                .onHover { hovered = $0 ? entry.id : hovered == entry.id ? nil : hovered }
            }
        }
    }

    /// Stays inside the panel, so it cannot cover the app underneath or take the cursor away from the row.
    @ViewBuilder
    private var preview: some View {
        if let entry = store.history.entries.first(where: { $0.id == hovered && $0.kind == .image }) {
            ClipboardPreview(entry: entry, url: store.imageURL(for: entry))
                .allowsHitTesting(false)
                .transition(.opacity)
        }
    }
}

/// Larger picture of a hovered image, with its size.
struct ClipboardPreview: View {
    let entry: ClipboardEntry
    let url: URL?
    @State private var image: CGImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 130)
                    .clipShape(.rect(cornerRadius: 6))
            }
            Text("\(entry.title) · \(Format.bytes(Double(entry.byteCount), style: .precise))")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .padding(8)
        .background(.regularMaterial, in: .rect(cornerRadius: 10))
        .task(id: url) { image = await ClipboardIcon.load(url, size: 520) }
    }
}

/// Compact history opened by ⇧⌘V: type to filter, arrows and Return or a digit to use an entry.
public struct QuickPasteView: View {
    private let store: ClipboardStore
    private let now: Date?
    private let onUse: (ClipboardEntry) -> Void
    private let onCancel: () -> Void
    @State private var query = ""
    @State private var searchState: ClipboardSearch
    @State private var selection = 0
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
                .onChange(of: query) { selection = 0 }
                .onSubmit { _ = use(selection) }
                .onExitCommand(perform: onCancel)
                // On the field itself: it has the focus, and would otherwise keep these keys for its text.
                .onKeyPress(.upArrow) { move(-1) }
                .onKeyPress(.downArrow) { move(1) }
                .onKeyPress(characters: .decimalDigits) { press in
                    // Digits filter once something was typed, so a search for "404" still works.
                    guard query.isEmpty, let digit = Int(press.characters), digit > 0 else { return .ignored }
                    return use(digit - 1)
                }
            if entries.isEmpty {
                Text(store.history.entries.isEmpty ? loc("Nothing copied yet") : loc("No matches"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
            }
            ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                row(entry, index: index)
            }
            Text(loc("↑↓ select · ↩ paste · 1–9 · esc"))
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity)
        }
        .padding(10)
        .frame(width: 300)
        .onAppear { isFocused = true }
        .task(id: ClipboardSearchRequest(query: query, kind: nil, revision: store.revision)) {
            await searchState.update(
                history: store.history,
                request: ClipboardSearchRequest(query: query, kind: nil, revision: store.revision)
            )
        }
    }

    private func row(_ entry: ClipboardEntry, index: Int) -> some View {
        Button {
            onUse(entry)
        } label: {
            HStack(spacing: 8) {
                ClipboardIcon(entry: entry, imageURL: store.thumbnailURL(for: entry), isSelected: index == selection)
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
                Text("\(index + 1)").font(.system(size: 11)).opacity(0.6)
            }
            .padding(5)
            .background(index == selection ? Palette.blue : .clear, in: .rect(cornerRadius: 7))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func move(_ step: Int) -> KeyPress.Result {
        guard !entries.isEmpty else { return .ignored }
        selection = min(max(selection + step, 0), entries.count - 1)
        return .handled
    }

    private func use(_ index: Int) -> KeyPress.Result {
        guard entries.indices.contains(index) else { return .ignored }
        onUse(entries[index])
        return .handled
    }
}
