import GlassWorkCore
import SwiftUI
import UniformTypeIdentifiers

/// A line between groups of tiles. It sits in the gap between two slots and takes no room of its own, so the
/// bar's layout and hover are the same with it or without it.
struct DockDivider: View {
    let position: DockPosition
    let length: CGFloat

    var body: some View {
        let gap = DockBarLayout.spacing / 2
        Rectangle()
            .fill(.primary.opacity(0.22))
            .frame(width: position.isVertical ? length * 0.8 : 1, height: position.isVertical ? 1 : length * 0.8)
            .offset(x: position.isVertical ? 0 : gap, y: position.isVertical ? gap : 0)
            .allowsHitTesting(false)
    }
}

/// The previous and next buttons of a Dock with more widgets than room. The next button also shows where you are.
struct DockPagerTile: View {
    enum Direction {
        case previous, next
    }

    let direction: Direction
    let size: CGFloat
    let arrangement: DockArrangement
    var position = DockPosition.bottom
    let action: () -> Void

    private static let mostDots = 5

    private var isLastPage: Bool {
        arrangement.page >= arrangement.pageCount - 1
    }

    private var symbol: String {
        switch (direction, position.isVertical) {
        case (.previous, false): "chevron.left"
        case (.next, false): "chevron.right"
        case (.previous, true): "chevron.up"
        case (.next, true): "chevron.down"
        }
    }

    private var title: String {
        switch direction {
        case .previous: loc("Previous set")
        case .next: loc("Next set: \(arrangement.hiddenWidgets) more widgets")
        }
    }

    var body: some View {
        Button(action: action) {
            DockIndicated(position: position, isLit: false) {
                VStack(spacing: size * 0.1) {
                    Image(systemName: symbol)
                        .font(.system(size: size * 0.22, weight: .semibold))
                        .frame(width: size * 0.5, height: size * 0.5)
                        .background(.primary.opacity(0.14), in: .circle)
                    if direction == .next {
                        dots
                    }
                }
                .frame(width: size, height: size)
            }
        }
        .buttonStyle(.plain)
        .disabled(direction == .next && isLastPage)
        .help(title)
    }

    private var dots: some View {
        HStack(spacing: 3) {
            ForEach(0 ..< min(arrangement.pageCount, Self.mostDots), id: \.self) { index in
                Circle()
                    .fill(.primary.opacity(index == arrangement.page ? 0.9 : 0.3))
                    .frame(width: 4, height: 4)
            }
        }
    }
}

/// A folder in the Dock. Downloads shows how far its files have come.
struct StackTile: View {
    let stack: DockStack
    let files: [DockFile]
    let size: CGFloat
    var position = DockPosition.bottom
    /// What a drag from the tile carries. Without it the tile is only a button, as in Settings.
    var dragItems: (() -> [DockDragItem])?
    var dragging: (Bool) -> Void = { _ in }
    /// Files dropped here are still being moved or copied.
    var isBusy = false
    let action: () -> Void

    private var progress: Double? {
        stack.isDownloads ? DockFiles.overallProgress(files) : nil
    }

    /// The name, and how far Downloads has come.
    static func title(_ stack: DockStack, files: [DockFile]) -> String {
        let progress = stack.isDownloads ? DockFiles.overallProgress(files) : nil
        return progress.map { "\(stack.name) · \(Format.percent($0))" } ?? stack.name
    }

    var body: some View {
        if let dragItems {
            tile
                .overlay { DockDragSource(items: dragItems, click: { _ in action() }, dragging: dragging) }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(stack.name)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction(.default, action)
        } else {
            Button(action: action) { tile }.buttonStyle(.plain)
        }
    }

    private var tile: some View {
        DockIndicated(position: position, isLit: false) {
            ZStack(alignment: .bottom) {
                if stack.showsAsFolder {
                    Image(nsImage: NSWorkspace.shared.icon(for: .folder))
                        .resizable()
                        .frame(width: size, height: size)
                } else {
                    RoundedRectangle(cornerRadius: size / 4.5)
                        .fill(Palette.blue.gradient)
                    Image(systemName: stack.isDownloads ? "arrow.down.to.line" : "doc.on.doc.fill")
                        .font(.system(size: size * 0.42, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(width: size, height: size)
                }
                if let progress {
                    ThinBar(value: progress, tint: .white)
                        .padding(.horizontal, size * 0.14)
                        .padding(.bottom, size * 0.1)
                }
            }
            .frame(width: size, height: size)
            .overlay(alignment: .topTrailing) {
                if isBusy {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.system(size: size * 0.2, weight: .bold))
                        .symbolEffect(.rotate, options: .repeat(.continuous))
                        .foregroundStyle(.white)
                        .frame(width: size * 0.36, height: size * 0.36)
                        .background(.black.opacity(0.6), in: .circle)
                        .accessibilityLabel(loc("Copying files"))
                }
            }
        }
    }
}

/// Right-click on a stack.
struct StackMenu: View {
    let stack: DockStack
    let actions: DockActions

    var body: some View {
        Button(loc("Open in Finder")) { actions.showFolder(stack.path) }
        StackOptions(stack: stack) { change in actions.update { DockLayout.editing(stack, in: $0, change) } }
        Divider()
        Button(loc("Remove from Dock")) { actions.update { DockLayout.removing(.stack(stack), from: $0) } }
    }
}

/// Sort by, Display as and Show as, for the menu on the tile and the list in Settings.
struct StackOptions: View {
    let stack: DockStack
    let edit: (@escaping (inout DockStack) -> Void) -> Void

    var body: some View {
        Picker(loc("Sort by"), selection: Binding(get: { stack.sort }, set: { value in edit { $0.sort = value } })) {
            ForEach(DockStackSort.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        Picker(
            loc("Display as"),
            selection: Binding(get: { stack.style }, set: { value in edit { $0.style = value } })
        ) {
            ForEach(DockStackStyle.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        Picker(
            loc("Show as"),
            selection: Binding(get: { stack.showsAsFolder }, set: { value in edit { $0.showsAsFolder = value } })
        ) {
            Text(loc("Stack")).tag(false)
            Text(loc("Folder")).tag(true)
        }
    }
}

public extension DockStackStyle {
    var title: String {
        switch self {
        case .fan: loc("Dock stack fan")
        case .grid: loc("Grid")
        case .list: loc("List")
        }
    }
}

public extension DockStackSort {
    var title: String {
        switch self {
        case .dateAdded: loc("Date Added")
        case .name: loc("Name")
        case .dateModified: loc("Date Modified")
        case .dateCreated: loc("Date Created")
        case .kind: loc("Kind")
        }
    }
}

/// Icons come from the file's type and never from its path: asking for a file's own icon would read inside a
/// folder macOS may guard, and icons here must not depend on what is on the disk.
@MainActor
enum DockFileIcons {
    static func icon(for file: DockFile, size: CGFloat) -> NSImage {
        let key = file.isFolder ? "/" : file.typeExtension
        return IconCache.shared.image(for: "type:\(key)", size: size, resample: false) {
            let type = file.isFolder ? UTType.folder : UTType(filenameExtension: key) ?? .data
            return NSWorkspace.shared.icon(for: type)
        } ?? NSImage()
    }
}

struct DockFileIcon: View {
    let file: DockFile
    let size: CGFloat

    var body: some View {
        Image(nsImage: DockFileIcons.icon(for: file, size: size))
            .resizable()
            .frame(width: size, height: size)
    }
}

/// What opens above a stack's tile. As with panels, the host adds the glass: tinted glass drawn off screen hides
/// everything under it, and snapshots could not see the card.
struct StackCard: View {
    let stack: DockStack
    let files: [DockFile]
    var position = DockPosition.bottom
    let actions: DockActions
    var now = Date.now
    /// Files already selected, for snapshots.
    var selection = DockFileSelection()
    let close: () -> Void

    var body: some View {
        if stack.showsFan(at: position) {
            StackFan(stack: stack, files: files, actions: actions, close: close)
        } else if stack.style != .list {
            StackGrid(stack: stack, files: files, actions: actions, close: close, selection: selection)
        } else {
            DownloadsCard(stack: stack, files: files, actions: actions, now: now, close: close, selection: selection)
        }
    }
}

/// Makes a file draggable out of the Dock and selectable with ⌘ and ⇧: a click opens it, and moving the pointer
/// with the button down drags it, with the rest of the selection when it is part of one.
struct DockFileInteraction: ViewModifier {
    let file: DockFile
    let order: [DockFile]
    @Binding var selection: DockFileSelection
    let actions: DockActions
    let close: () -> Void

    func body(content: Content) -> some View {
        content
            .background {
                if selection.selected.contains(file.path) {
                    RoundedRectangle(cornerRadius: 8).fill(Palette.blue.opacity(0.28))
                }
            }
            .overlay {
                DockDragSource(items: items, click: click, dragging: actions.dragging)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(.default) { click(DockClickKeys()) }
    }

    private func items() -> [DockDragItem] {
        let byPath = Dictionary(order.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        return selection.grab(file.path, order: order.map(\.path)).compactMap { path in
            byPath[path].map { DockDragItem.file(at: path, image: DockFileIcons.icon(for: $0, size: 48)) }
        }
    }

    private func click(_ keys: DockClickKeys) {
        if selection.click(file.path, command: keys.command, shift: keys.shift, order: order.map(\.path)) {
            actions.openFile(file.path)
            close()
        }
    }
}

extension View {
    func dockFile(
        _ file: DockFile,
        in order: [DockFile],
        selection: Binding<DockFileSelection>,
        actions: DockActions,
        close: @escaping () -> Void
    ) -> some View {
        modifier(DockFileInteraction(file: file, order: order, selection: selection, actions: actions, close: close))
    }
}

/// The newest files in an arc, the newest nearest the Dock.
struct StackFan: View {
    let stack: DockStack
    let files: [DockFile]
    let actions: DockActions
    let close: () -> Void

    @State var selection = DockFileSelection()

    private var shown: [DockFile] {
        Array(DockFiles.ordered(files, by: stack.sort).prefix(DockFiles.fanLimit))
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            Button(loc("Open in Finder")) {
                actions.showFolder(stack.path)
                close()
            }
            .buttonStyle(.plain)
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 14)
            .padding(.vertical, 5)
            .background(.regularMaterial, in: .capsule)
            .offset(x: DockFan.offset(at: shown.count))
            KeyboardNavigationRows(Array(shown.enumerated().reversed()), id: \.element.id, activate: { _, file in
                actions.openFile(file.path)
                close()
            }) { index, file in
                row(file).offset(x: DockFan.offset(at: index))
            }
        }
        .keyboardListNavigation(onEscape: close)
    }

    private func row(_ file: DockFile) -> some View {
        HStack(spacing: 10) {
            // Stands straight on the wallpaper, so it is white in both themes, as in the design.
            Text(file.name)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white)
                .lineLimit(1)
                .shadow(color: .black.opacity(0.6), radius: 2)
            DockFileIcon(file: file, size: 48)
        }
        .dockFile(file, in: shown, selection: $selection, actions: actions, close: close)
        .modifier(DockFilePreview(file: file, edge: .leading))
    }
}

/// A stack's files on a glass card, four to a row.
struct StackGrid: View {
    let stack: DockStack
    let files: [DockFile]
    let actions: DockActions
    let close: () -> Void
    @Environment(\.dockCardRoom) private var room
    @State var selection = DockFileSelection()

    private var ordered: [DockFile] {
        DockFiles.ordered(files, by: stack.sort)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(stack.name).font(.system(size: 15, weight: .semibold))
                Spacer()
                Button(loc("Open in Finder")) {
                    actions.showFolder(stack.path)
                    close()
                }
                .buttonStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(Palette.blue.asText)
            }
            if files.isEmpty {
                WidgetEmptyState(symbol: "folder", title: loc("This folder is empty")).frame(height: 120)
            } else {
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(88), spacing: 8), count: 4), spacing: 14) {
                        KeyboardNavigationRows(ordered, activate: { file in
                            actions.openFile(file.path)
                            close()
                        }) { cell($0) }
                    }
                }
                .frame(maxHeight: ScreenFit.scrollHeight(design: 320, chrome: 90, room: room))
            }
        }
        .padding(16)
        .frame(width: 420)
        .keyboardListNavigation(columns: 4, horizontal: true, onEscape: close)
    }

    private func cell(_ file: DockFile) -> some View {
        VStack(spacing: 4) {
            DockFileIcon(file: file, size: 52)
            Text(file.name).font(.system(size: 11)).lineLimit(1).truncationMode(.middle)
        }
        .dockFile(file, in: ordered, selection: $selection, actions: actions, close: close)
        .modifier(DockFilePreview(file: file))
    }
}

/// A stack as a list, such as Downloads: search, progress, and files that can be dragged out.
struct DownloadsCard: View {
    let stack: DockStack
    let files: [DockFile]
    let actions: DockActions
    var now = Date.now
    let close: () -> Void
    @State private var query = ""
    @State var selection = DockFileSelection()
    @Environment(\.dockCardRoom) private var room

    private var shown: [DockFile] {
        DockFiles.matching(DockFiles.ordered(files, by: stack.sort), query: query)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(stack.name).font(.system(size: 15, weight: .semibold))
                Spacer()
                Text(stack.sort.title).font(.system(size: 12)).foregroundStyle(.secondary)
            }
            if files.isEmpty {
                if stack.isDownloads {
                    WidgetEmptyState(
                        symbol: "arrow.down.to.line",
                        title: loc("No downloads yet"),
                        detail: loc("Files you download appear here, newest first.")
                    )
                    .frame(height: 150)
                } else {
                    WidgetEmptyState(symbol: "folder", title: loc("This folder is empty")).frame(height: 120)
                }
            } else {
                TextField(loc(stack.isDownloads ? "Search downloads" : "Search"), text: $query)
                    .textFieldStyle(.roundedBorder)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        KeyboardNavigationRows(shown, activate: { file in
                            actions.openFile(file.path)
                            close()
                        }) { row($0) }
                    }
                }
                .frame(maxHeight: ScreenFit.scrollHeight(design: 280, chrome: 140, room: room))
                Button(loc("Open in Finder")) {
                    actions.showFolder(stack.path)
                    close()
                }
                .buttonStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(Palette.blue.asText)
            }
        }
        .keyboardListNavigation(searchField: true, onEscape: close)
        .padding(16)
        .frame(width: 380)
    }

    @ViewBuilder
    private func row(_ file: DockFile) -> some View {
        if file.isDownloading {
            HStack(spacing: 8) {
                content(file)
                Button { actions.cancelDownload(file.path) } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(loc("Cancel Download"))
                .accessibilityLabel(loc("Cancel Download"))
            }
        } else {
            content(file)
                .dockFile(file, in: shown, selection: $selection, actions: actions, close: close)
                .modifier(DockFilePreview(file: file))
        }
    }

    private func content(_ file: DockFile) -> some View {
        HStack(spacing: 10) {
            DockFileIcon(file: file, size: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(file.name).font(.system(size: 13)).lineLimit(1).truncationMode(.middle)
                Text(detail(file)).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                if file.isDownloading {
                    ThinBar(value: file.progress ?? 0, tint: Palette.blue)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
    }

    private func detail(_ file: DockFile) -> String {
        guard file.isDownloading else {
            let age = RelativeDateTimeFormatter().localizedString(for: file.added, relativeTo: now)
            return file.isFolder ? age : "\(Format.bytes(Double(file.size), style: .precise)) · \(age)"
        }
        return file.progress.map { loc("Downloading: \(Format.percent($0))") } ?? loc("Downloading…")
    }
}
