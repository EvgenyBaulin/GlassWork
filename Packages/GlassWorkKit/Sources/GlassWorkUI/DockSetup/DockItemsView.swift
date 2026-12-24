import AppKit
import GlassWorkCore
import SwiftUI
import UniformTypeIdentifiers

/// Items: the apps and folders, the widgets, and the folders and stacks next to the Trash. Tiles are dragged to
/// reorder; the Finder and the Trash stay where they are.
struct DockItemsView: View {
    let store: SettingsStore
    let monitor: SystemMonitor
    @State private var selectedFolder: UUID?
    @State private var configuring: ModuleID?
    @FocusState private var isNaming: Bool
    private static let tile = 36.96
    private static let gap = 7.0

    private var items: [DockItem] {
        store.settings.dock.items
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            card(
                title: loc("Apps and folders"),
                note: loc("Drag to reorder. Drop an icon on another for a folder.")
            ) {
                Button { newFolder() } label: { addLabel(loc("New app folder")) }.buttonStyle(.plain)
                Button { addApp() } label: { addLabel(loc("Add app")) }.buttonStyle(.plain)
            } content: {
                grid(items.filter { Self.kind($0) == 0 }, kind: 0)
                if let folder = store.settings.dock.folders.first(where: { $0.id == selectedFolder }) {
                    TextField(loc("Folder name"), text: Binding(
                        get: { folder.name },
                        set: { name in update { DockLayout.rename(folder: folder.id, to: name, in: $0) } }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .focused($isNaming)
                    .task(id: selectedFolder) { isNaming = true }
                }
            }
            card(
                title: loc("Widgets"),
                note: loc("A click runs the quick action, holding opens the card.")
            ) {
                addWidgetMenu
            } content: {
                grid(items.filter { Self.kind($0) == 1 }, kind: 1)
            }
            card(title: loc("Next to the Trash"), note: loc("Folders and stacks.")) {
                addFolderMenu
            } content: {
                grid(items.filter { Self.kind($0) == 2 }, kind: 2, endsWithTrash: true)
            }
        }
        .sheet(item: $configuring) { module in
            SharedDataSettings(
                module: module,
                store: store,
                agenda: monitor.agenda,
                rates: monitor.rates,
                weather: monitor.weather,
                everyday: monitor.everyday,
                player: monitor.nowPlaying,
                snapshot: monitor.widgetSnapshot(for: [.git, .containers, .devServers, .github])
            )
            .task {
                // The devices are otherwise read only while their tile is wanted.
                if module == .simulators { await monitor.simulators.refresh() }
            }
        }
    }

    // MARK: - Layout

    private func card(
        title: String,
        note: String,
        @ViewBuilder button: () -> some View,
        @ViewBuilder content: () -> some View
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(title).font(.system(size: 12.5, weight: .semibold))
                Spacer(minLength: 0)
                button()
            }
            Text(note).font(.system(size: 11)).foregroundStyle(SetupStyle.note)
                .fixedSize(horizontal: false, vertical: true)
            content()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .setupCard()
    }

    private func addLabel(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 11.18, weight: .semibold))
            .padding(.horizontal, 12.04)
            .padding(.vertical, 5.16)
            .background(SetupStyle.button, in: .rect(cornerRadius: 8.6))
            .contentShape(.rect(cornerRadius: 8.6))
    }

    private func grid(_ shown: [DockItem], kind: Int, endsWithTrash: Bool = false) -> some View {
        let columns = [GridItem(.adaptive(minimum: Self.tile, maximum: Self.tile), spacing: Self.gap, alignment: .top)]
        return LazyVGrid(columns: columns, alignment: .leading, spacing: Self.gap) {
            KeyboardNavigationRows(shown, activate: { item in
                if case let .folder(folder) = item {
                    selectedFolder = folder.id
                    isNaming = true
                }
            }) { item in
                tile(item, kind: kind)
            }
            if endsWithTrash {
                TrashTile(isFull: false, size: Self.tile) {}
                    .frame(width: Self.tile, height: Self.tile, alignment: .top)
            }
            // Dropping here puts the tile last.
            Color.clear
                .frame(width: Self.tile, height: Self.tile)
                .dropDestination(for: String.self) { ids, _ in drop(ids, onto: nil, kind: kind, at: 0) }
        }
    }

    @ViewBuilder
    private func tile(_ item: DockItem, kind: Int) -> some View {
        let isFixed = if case let .app(app) = item { app.isFinder } else { false }
        let base = content(of: item)
            .frame(width: Self.tile, height: kind == 0 ? 42.24 : Self.tile, alignment: .top)
            .contextMenu { menu(for: item) }
            .dropDestination(for: String.self) { ids, location in
                !isFixed && drop(ids, onto: item, kind: kind, at: location.x)
            }
        if isFixed {
            base
        } else {
            base.draggable(item.id)
        }
    }

    @ViewBuilder
    private func content(of item: DockItem) -> some View {
        switch item {
        case let .app(app):
            AppIcon(app: app, size: Self.tile).help(app.name)
        case let .folder(folder):
            FolderTile(folder: folder, size: Self.tile, isRunning: false, showsIndicator: false) {
                selectedFolder = folder.id
                isNaming = true
            }
            .overlay {
                if selectedFolder == folder.id {
                    RoundedRectangle(cornerRadius: 8).strokeBorder(Color.accentColor, lineWidth: 2)
                }
            }
            .help(folder.name)
        case let .widget(module):
            WidgetTile(module: module, size: Self.tile, monitor: monitor, click: {}, hold: {})
                .help("\(module.title). \(module.dockClickTitle)")
        case let .stack(stack):
            StackTile(stack: stack, files: [], size: Self.tile) {}
                .help(stack.name)
        }
    }

    // MARK: - Editing

    /// Apps and folders are one kind, widgets another, stacks a third: a tile only moves among its own.
    private static func kind(_ item: DockItem) -> Int {
        switch item {
        case .app, .folder: 0
        case .widget: 1
        case .stack: 2
        }
    }

    @ViewBuilder
    private func menu(for item: DockItem) -> some View {
        switch item {
        case let .app(app):
            if !app.isFinder { removeButton(item) }
        case let .folder(folder):
            Button(loc("Rename…")) { selectedFolder = folder.id; isNaming = true }
            Button(loc("Ungroup")) { update { DockLayout.ungroup(folder, in: $0) } }
            removeButton(item)
        case let .widget(module):
            let configurable: [ModuleID] = [
                .calendar, .endsIn, .rates, .todos, .weather, .worldClocks, .nowPlaying, .clipboard, .keepAwake,
                .aiUsage,
            ]
            if configurable.contains(module) || DeveloperSettingsSection.modules.contains(module) {
                Button(loc("Configure…")) { configuring = module }
            }
            removeButton(item)
        case let .stack(stack):
            StackOptions(stack: stack) { change in update { DockLayout.editing(stack, in: $0, change) } }
            removeButton(item)
        }
    }

    private func removeButton(_ item: DockItem) -> some View {
        Button(loc("Remove from Dock")) { update { DockLayout.removing(item, from: $0) } }
    }

    private func update(_ change: @escaping ([DockItem]) -> [DockItem]) {
        store.update { $0.dock.items = change($0.dock.items) }
    }

    /// An app dropped on the right of another app makes a folder, on a folder joins it, and on the left of a tile
    /// goes in front of it.
    private func drop(_ ids: [String], onto target: DockItem?, kind: Int, at x: Double) -> Bool {
        guard let id = ids.first, let dragged = items.first(where: { $0.id == id }),
              dragged != target, Self.kind(dragged) == kind else { return false }
        if case let .app(app) = dragged, app.isFinder { return false }
        let joins = x >= Self.tile * 0.3
        update { current in
            if case let .app(app) = dragged, joins, let target {
                switch target {
                case let .app(other) where !other.isFinder:
                    return DockLayout.drop(
                        app,
                        onto: other,
                        in: current,
                        making: DockLayout.newFolder(named: loc("New Folder"), in: current)
                    )
                case let .folder(folder):
                    return DockLayout.drop(app, into: folder, in: current)
                default:
                    break
                }
            }
            return DockLayout.moving(dragged, onto: target, in: current)
        }
        return true
    }

    // MARK: - Adding

    private func newFolder() {
        store.update { settings in
            selectedFolder = DockLayout.insertNewFolder(named: loc("New Folder"), into: &settings.dock.items).id
        }
        isNaming = true
    }

    private var widgets: [ModuleID] {
        store.settings.dock.widgets
    }

    private var addWidgetMenu: some View {
        Menu {
            ForEach(ModuleID.dockWidgets.filter { !widgets.contains($0) }) { module in
                Button(module.title) { update { DockLayout.setting(widgets: widgets + [module], in: $0) } }
            }
        } label: {
            addLabel(loc("Add widget"))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    private var addFolderMenu: some View {
        Menu {
            Button(loc("Add Downloads")) { update { DockLayout.adding(.downloads(name: loc("Downloads")), to: $0) } }
                .disabled(store.settings.dock.stacks.contains(where: \.isDownloads))
            Button(loc("Add Folder…")) { chooseFolder() }
        } label: {
            addLabel(loc("Add folder"))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    private func addApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(filePath: "/Applications")
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        let apps = panel.urls.map {
            DockApp(path: $0.path(percentEncoded: false), name: $0.deletingPathExtension().lastPathComponent)
        }
        update { current in
            var result = current
            for app in apps where !result.contains(.app(app)) {
                // After the last app or folder, so it stays with them.
                let end = result.lastIndex { Self.kind($0) == 0 }.map { $0 + 1 } ?? result.count
                result.insert(.app(app), at: end)
            }
            return result
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        update {
            DockLayout.adding(DockStack(path: url.path(percentEncoded: false), name: url.lastPathComponent), to: $0)
        }
    }
}
