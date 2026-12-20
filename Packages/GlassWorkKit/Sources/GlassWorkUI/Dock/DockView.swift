import GlassWorkCore
import SwiftUI

public extension DockPosition {
    var title: String {
        switch self {
        case .bottom: loc("Dock position bottom")
        case .left: loc("Dock position left")
        case .right: loc("Dock position right")
        }
    }
}

public extension ModuleID {
    /// What a click on this widget in the Dock does, for Settings.
    var dockClickTitle: String {
        switch self {
        case .timers: loc("Click: start 25 min")
        case .stopwatch: loc("Click: start or stop")
        case .nowPlaying: loc("Click: play or pause")
        case .devServers: loc("Click: open in browser")
        case .calendar, .endsIn: loc("Click: join call")
        default: loc("Click: open card")
        }
    }
}

/// What the Dock can ask the app to do.
/// What the Trash at the end of the Dock can do.
@MainActor
public struct DockTrashActions {
    public var open: () -> Void
    /// Asks first: emptying cannot be undone.
    public var empty: () -> Void
    public var moveToTrash: ([URL]) -> Void

    public init(
        open: @escaping () -> Void = {},
        empty: @escaping () -> Void = {},
        moveToTrash: @escaping ([URL]) -> Void = { _ in }
    ) {
        self.open = open
        self.empty = empty
        self.moveToTrash = moveToTrash
    }
}

public struct DockActions {
    public var open: (DockApp) -> Void
    /// A click on a widget runs its quick action.
    public var clickWidget: (ModuleID) -> Void
    /// Press and hold on a widget opens its card.
    public var holdWidget: (ModuleID) -> Void
    public var update: (([DockItem]) -> [DockItem]) -> Void
    /// Tells the window what to make room for.
    public var needsSpace: (DockSpace) -> Void
    /// What the right-click menu offers for an app right now.
    public var commands: (DockApp) -> [DockAppCommand]
    public var perform: (DockAppCommand, DockApp) -> Void
    /// Moves the widgets on show by this many sets.
    public var turnPage: (Int) -> Void
    /// Opens a file from a stack.
    public var openFile: (String) -> Void
    /// Moves a download that is still arriving to the Trash, by path. Set by the app.
    public var cancelDownload: (String) -> Void = { _ in }
    /// Opens a stack's folder in Finder.
    public var showFolder: (String) -> Void
    /// Changes Dock settings other than the items, such as magnification.
    public var change: ((inout DockSettings) -> Void) -> Void
    /// Every preset on offer.
    public var presets: () -> [DockPreset]
    public var applyPreset: (DockPreset) -> Void
    /// Asks for a name and saves the Dock as a preset.
    public var savePreset: () -> Void
    public var openSettings: () -> Void
    /// Set by the app; without it the Trash only shows.
    public var trash: DockTrashActions?
    /// Leaves presets: their widgets and folders go. Set by the app.
    public var turnOffPreset: (() -> Void)?
    /// The item under the pointer, for its name label. Set by the app; without it there is no label.
    public var hover: ((DockHover) -> Void)?
    /// The windows of a running app, front to back. Set by the app; without it the menu lists none.
    public var windows: (DockApp) -> [DockWindowItem] = { _ in [] }
    /// Brings one of those windows forward.
    public var raiseWindow: (DockApp, DockWindowItem) -> Void = { _, _ in }
    /// The app has a New Window item in its menus, which GlassWork can choose.
    public var canOpenNewWindow: (DockApp) -> Bool = { _ in false }
    public var newWindow: (DockApp) -> Void = { _ in }
    /// A click on an app tile, with the modifier keys held. Without it a click just opens the app.
    public var click: ((DockApp, DockClickModifiers) -> Void)?

    public init(
        open: @escaping (DockApp) -> Void,
        clickWidget: @escaping (ModuleID) -> Void,
        holdWidget: @escaping (ModuleID) -> Void,
        update: @escaping (([DockItem]) -> [DockItem]) -> Void,
        needsSpace: @escaping (DockSpace) -> Void,
        commands: @escaping (DockApp) -> [DockAppCommand] = { _ in [] },
        perform: @escaping (DockAppCommand, DockApp) -> Void = { _, _ in },
        turnPage: @escaping (Int) -> Void = { _ in },
        openFile: @escaping (String) -> Void = { _ in },
        showFolder: @escaping (String) -> Void = { _ in },
        change: @escaping ((inout DockSettings) -> Void) -> Void = { _ in },
        presets: @escaping () -> [DockPreset] = { [] },
        applyPreset: @escaping (DockPreset) -> Void = { _ in },
        savePreset: @escaping () -> Void = {},
        openSettings: @escaping () -> Void = {}
    ) {
        self.open = open
        self.clickWidget = clickWidget
        self.holdWidget = holdWidget
        self.update = update
        self.needsSpace = needsSpace
        self.commands = commands
        self.perform = perform
        self.turnPage = turnPage
        self.openFile = openFile
        self.showFolder = showFolder
        self.change = change
        self.presets = presets
        self.applyPreset = applyPreset
        self.savePreset = savePreset
        self.openSettings = openSettings
    }
}

/// The Dock: apps, folders, stacks and live widgets on a glass bar.
public extension EnvironmentValues {
    /// How tall a folder or stack card may be in the Dock window. Nil leaves it at its design size.
    @Entry var dockCardRoom: Double?
}

public struct DockView: View {
    private let state: DockLiveState
    private let monitor: SystemMonitor
    private let actions: DockActions
    /// Distance from the middle of the Dock, which stays put however wide the bar gets.
    @State private var pointer: Double?
    /// The app or folder an app is being dragged over.
    @State private var dropTarget: String?
    /// The tile an app has been held over long enough for a drop to make a folder.
    @State private var holdReady: String?
    @State private var holdTimer: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    private static let canvas = "dock"
    /// Quick enough to feel attached to the pointer, long enough not to pop.
    private static let hoverAnimation = Animation.easeOut(duration: 0.14)
    /// How long an app is held over another before the tile shows it will become a folder.
    private static let holdToFolder = Duration.milliseconds(600)

    /// - Parameter pointer: Where the pointer starts, measured from the middle of the Dock.
    public init(state: DockLiveState, monitor: SystemMonitor, actions: DockActions, pointer: Double? = nil) {
        self.state = state
        self.monitor = monitor
        self.actions = actions
        _pointer = State(initialValue: pointer)
    }

    private var settings: DockSettings {
        state.fittedSettings
    }

    private var running: Set<String> {
        state.running
    }

    private var position: DockPosition {
        settings.position
    }

    /// Read fresh from settings, so renaming a folder does not leave the card holding the old one.
    private var openItem: DockItem? {
        settings.items.first { $0.id == state.openCard }
    }

    private var space: DockSpace {
        if openItem != nil {
            return .folder
        }
        return pointer == nil ? .rest : .magnified
    }

    /// The edge of the screen the Dock stands on.
    private var edge: Alignment {
        switch position {
        case .bottom: .bottom
        case .left: .leading
        case .right: .trailing
        }
    }

    /// Everything hangs from the screen's edge, so the window can change size without the bar moving.
    public var body: some View {
        GeometryReader { proxy in
            let length = position.isVertical ? proxy.size.height : proxy.size.width
            ZStack(alignment: edge) {
                if let openItem {
                    let offset = cardOffset(of: openItem, windowLength: length)
                    card(openItem)
                        .environment(
                            \.dockCardRoom,
                            position.isVertical ? proxy.size.height : proxy.size.height - cardLift
                        )
                        .padding(cardEdge, cardLift)
                        .offset(x: position.isVertical ? 0 : offset, y: position.isVertical ? offset : 0)
                }
                bar(middle: length / 2)
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: edge)
        }
        .coordinateSpace(.named(Self.canvas))
        .onChange(of: space) { _, space in actions.needsSpace(space) }
        .onChange(of: dropTarget) { _, target in startHold(on: target) }
        .onChange(of: holdReady) { _, ready in springOpen(ready) }
    }

    /// Holding a dragged app over a folder opens its card before the drop, so the app can be put at a place in it.
    private func springOpen(_ id: String?) {
        guard let id, case .folder = settings.items.first(where: { $0.id == id }) else { return }
        state.openCard = id
    }

    private func startHold(on target: String?) {
        holdTimer?.cancel()
        holdReady = nil
        guard let target else { return }
        holdTimer = Task {
            try? await Task.sleep(for: Self.holdToFolder)
            guard !Task.isCancelled else { return }
            holdReady = target
        }
    }

    @ViewBuilder
    private func card(_ item: DockItem) -> some View {
        switch item {
        case let .folder(folder):
            FolderCard(folder: folder, actions: actions) { state.openCard = nil }
                // An app from the bar dropped on the open card joins the folder.
                .dropDestination(for: String.self) { paths, _ in
                    drop(paths) { dragged, items in DockLayout.drop(dragged, into: folder, in: items) }
                }
        case let .stack(stack):
            let card = StackCard(
                stack: stack,
                files: state.files[stack.path] ?? [],
                position: position,
                actions: actions
            ) { state.openCard = nil }
            // A fan stands straight on the desktop.
            if stack.showsFan(at: position) {
                card
            } else {
                card.modifier(PanelGlass())
            }
        case .app, .widget:
            EmptyView()
        }
    }

    /// A card stands by its tile for as far as the window allows.
    private func cardOffset(of item: DockItem, windowLength: Double) -> Double {
        let slots = state.arrangement.slots
        guard let index = slots.firstIndex(of: .item(item)) else { return 0 }
        return DockBarLayout.cardOffset(
            center: DockBarLayout.slotCenter(index, count: slots.count, base: settings.iconSize),
            cardLength: position.isVertical ? DockBarLayout.folderCardHeight : DockBarLayout.folderCardWidth,
            windowLength: windowLength
        )
    }

    private var cardEdge: Edge.Set {
        switch position {
        case .bottom: .bottom
        case .left: .leading
        case .right: .trailing
        }
    }

    private var cardLift: Double {
        DockBarLayout.restHeight(base: settings.iconSize) + DockBarLayout.growth(settings) + DockBarLayout.folderCardGap
    }

    private var stack: AnyLayout {
        switch position {
        case .bottom: AnyLayout(HStackLayout(alignment: .bottom, spacing: DockBarLayout.spacing))
        case .left: AnyLayout(VStackLayout(alignment: .leading, spacing: DockBarLayout.spacing))
        case .right: AnyLayout(VStackLayout(alignment: .trailing, spacing: DockBarLayout.spacing))
        }
    }

    private func bar(middle: Double) -> some View {
        let arrangement = state.arrangement
        let layout = DockBarLayout(
            count: arrangement.slots.count,
            base: settings.iconSize,
            magnified: settings.magnifiedSize,
            pointer: settings.magnifies ? pointer : nil
        )
        return stack {
            ForEach(Array(arrangement.slots.enumerated()), id: \.element.id) { index, slot in
                self.slot(slot, size: layout.sizes[index], arrangement: arrangement)
                    .overlay(alignment: position.isVertical ? .bottom : .trailing) {
                        if arrangement.dividers.contains(index) {
                            DockDivider(position: position, length: settings.iconSize)
                        }
                    }
            }
        }
        .padding(DockBarLayout.padding)
        // An app dragged out of a folder's card and dropped on the bar goes back to the top level.
        .dropDestination(for: String.self) { payloads, _ in
            takeOut(payloads, before: nil)
        }
        .background(alignment: edge) {
            // Keeps its depth: icons grow out of it, away from the screen's edge.
            let depth = DockBarLayout.restHeight(base: settings.iconSize)
            Color.clear
                .frame(width: position.isVertical ? depth : nil, height: position.isVertical ? nil : depth)
                .glassEffect(.regular, in: .rect(cornerRadius: 22))
                .clipShape(.rect(cornerRadius: 22))
                .contentShape(.rect)
                .contextMenu {
                    DockBackgroundMenu(settings: state.settings, actions: actions) { state.openCard = $0 }
                }
        }
        .onContinuousHover(coordinateSpace: .named(Self.canvas)) { phase in
            switch phase {
            case let .active(location): movePointer(to: (position.isVertical ? location.y : location.x) - middle)
            case .ended: movePointer(to: nil)
            }
        }
        .offset(x: position.isVertical ? 0 : layout.centerX, y: position.isVertical ? layout.centerX : 0)
    }

    /// Entering and leaving animate. Moving does not need to: sizes already change continuously.
    private func movePointer(to position: Double?) {
        let target = settings.magnifies ? position : nil
        if (target == nil) == (pointer == nil) {
            pointer = target
        } else {
            withAnimation(Self.hoverAnimation) { pointer = target }
        }
    }

    @ViewBuilder
    private func slot(_ slot: DockSlot, size: CGFloat, arrangement: DockArrangement) -> some View {
        switch slot {
        case let .item(item):
            tile(item, size: size)
                .modifier(DockHoverLabel(id: item.id, text: label(item)) { actions.hover?($0) })
        case .previousPage:
            DockPagerTile(direction: .previous, size: size, arrangement: arrangement, position: position) {
                actions.turnPage(-1)
            }
        case .nextPage:
            DockPagerTile(direction: .next, size: size, arrangement: arrangement, position: position) {
                actions.turnPage(1)
            }
        case let .recent(app):
            recentTile(app, size: size)
                .modifier(DockHoverLabel(id: slot.id, text: app.name) { actions.hover?($0) })
        case let .running(app):
            runningTile(app, size: size)
                .modifier(DockHoverLabel(id: slot.id, text: app.name) { actions.hover?($0) })
                .transition(reducesMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.5)))
        case .trash:
            TrashTile(isFull: state.trashIsFull, size: size, position: position) { actions.trash?.open() }
                .modifier(DockHoverLabel(id: slot.id, text: loc("Trash")) { actions.hover?($0) })
                .contextMenu {
                    Button(loc("Open Trash")) { actions.trash?.open() }
                    Button(loc("Empty Trash…")) { actions.trash?.empty() }.disabled(!state.trashIsFull)
                }
                .dropDestination(for: URL.self) { urls, _ in
                    let files = urls.filter(\.isFileURL)
                    guard !files.isEmpty, let trash = actions.trash else { return false }
                    trash.moveToTrash(files)
                    return true
                }
        }
    }

    private func recentTile(_ app: DockApp, size: CGFloat) -> some View {
        AppTile(
            app: app,
            size: size,
            isRunning: running.contains(app.path),
            isLaunching: state.launching.contains(app.path),
            showsIndicator: settings.showsRunningIndicators,
            position: position,
            tile: DockTileStates.state(
                for: app,
                badges: state.badges,
                attention: state.attention,
                hidden: state.hidden
            )
        ) { click(app) }
            .contextMenu {
                DockAppMenu(app: app, actions: actions, folders: settings.folders, isPinned: false) {
                    state.openCard = $0
                }
            }
    }

    private func runningTile(_ app: DockApp, size: CGFloat) -> some View {
        RunningTile(
            app: app,
            size: size,
            isLaunching: state.launching.contains(app.path),
            showsIndicator: settings.showsRunningIndicators,
            showsClose: settings.showsCloseButton && actions.commands(app).contains(.quit),
            position: position,
            tile: DockTileStates.state(
                for: app,
                badges: state.badges,
                attention: state.attention,
                hidden: state.hidden
            ),
            action: { click(app) },
            quit: { actions.perform(.quit, app) }
        )
        .contextMenu {
            DockAppMenu(app: app, actions: actions, folders: settings.folders, isPinned: false) {
                state.openCard = $0
            }
        }
    }

    /// A click on an app tile, with the keys held when it happened.
    private func click(_ app: DockApp) {
        if let click = actions.click {
            click(app, .current)
        } else {
            actions.open(app)
        }
    }

    private func toggleCard(_ item: DockItem) {
        state.openCard = state.openCard == item.id ? nil : item.id
    }

    private func label(_ item: DockItem) -> String {
        var stackTitle = ""
        if case let .stack(stack) = item {
            stackTitle = StackTile.title(stack, files: state.files[stack.path] ?? [])
        }
        return DockLabelText.of(item, stackTitle: stackTitle)
    }

    @ViewBuilder
    private func tile(_ item: DockItem, size: CGFloat) -> some View {
        switch item {
        case let .app(app):
            appTile(app, item: item, size: size)
        case let .folder(folder):
            FolderTile(
                folder: folder,
                size: size,
                isRunning: folder.apps.contains { running.contains($0.path) },
                isLaunching: folder.apps.contains { state.launching.contains($0.path) },
                showsIndicator: settings.showsRunningIndicators,
                position: position,
                tile: DockTileStates.state(for: folder, badges: state.badges, attention: state.attention)
            ) { toggleCard(item) }
                .contextMenu { FolderMenu(folder: folder, actions: actions) { state.openCard = $0 } }
                .dropDestination(for: String.self) { paths, _ in
                    drop(paths) { dragged, items in DockLayout.drop(dragged, into: folder, in: items) }
                } isTargeted: { targeted in
                    dropTarget = targeted ? item.id : (dropTarget == item.id ? nil : dropTarget)
                }
                .modifier(DockDropHighlight(isTargeted: dropTarget == item.id, size: size))
        case let .widget(module):
            widgetTile(module, item: item, size: size)
        case let .stack(stack):
            StackTile(stack: stack, files: state.files[stack.path] ?? [], size: size, position: position) {
                toggleCard(item)
            }
            .contextMenu { StackMenu(stack: stack, actions: actions) }
        }
    }

    private func widgetTile(_ module: ModuleID, item: DockItem, size: CGFloat) -> some View {
        WidgetTile(
            module: module,
            size: size,
            monitor: monitor,
            position: position,
            click: { actions.clickWidget(module) },
            hold: { actions.holdWidget(module) }
        )
        .dropDestination(for: URL.self) { urls, _ in
            module == .shelf && ShelfDrop.add(urls, to: monitor.shelf)
        } isTargeted: { targeted in
            guard module == .shelf else { return }
            dropTarget = targeted ? item.id : (dropTarget == item.id ? nil : dropTarget)
        }
        .modifier(DockDropHighlight(isTargeted: dropTarget == item.id, size: size))
        .contextMenu {
            Button(loc("Open Card")) { actions.holdWidget(module) }
            Button(loc("Change Size…")) { actions.openSettings() }
            Divider()
            Button(loc("Remove from Dock")) { actions.update { DockLayout.removing(item, from: $0) } }
        }
    }
}

private extension DockView {
    /// An app on the bar: a drag source, and a target that makes a folder or takes an app out of one.
    @ViewBuilder
    func appTile(_ app: DockApp, item: DockItem, size: CGFloat) -> some View {
        let tile = AppTile(
            app: app,
            size: size,
            isRunning: running.contains(app.path),
            isLaunching: state.launching.contains(app.path),
            showsIndicator: settings.showsRunningIndicators,
            position: position,
            tile: DockTileStates.state(
                for: app,
                badges: state.badges,
                attention: state.attention,
                hidden: state.hidden
            )
        ) { click(app) }
            .contextMenu {
                DockAppMenu(app: app, actions: actions, folders: settings.folders) { state.openCard = $0 }
            }
        if app.isFinder {
            tile
        } else {
            tile.draggable(app.path)
                .dropDestination(for: String.self) { paths, _ in
                    if paths.first.map(DockDrag.parse)?.folder != nil {
                        return takeOut(paths, before: item)
                    }
                    return makeFolder(dropping: paths, onto: app)
                } isTargeted: { targeted in
                    dropTarget = targeted ? item.id : (dropTarget == item.id ? nil : dropTarget)
                }
                .modifier(DockDropHighlight(
                    isTargeted: dropTarget == item.id,
                    size: size,
                    isReady: holdReady == item.id
                ))
        }
    }

    /// An app dropped on another makes a folder named New Folder, whose card opens with the name ready to change.
    func makeFolder(dropping paths: [String], onto target: DockApp) -> Bool {
        guard !target.isFinder, let path = paths.first, let dragged = app(at: path),
              !dragged.isFinder, dragged.path != target.path else { return false }
        let folder = AppFolder(name: loc("New Folder"), apps: [])
        actions.update { DockLayout.drop(dragged, onto: target, in: $0, making: folder) }
        state.openCard = DockItem.folder(folder).id
        return true
    }

    /// Moves an app dragged out of a folder's card to the top level: in front of an item, or at the folder's side.
    func takeOut(_ payloads: [String], before target: DockItem?) -> Bool {
        guard let payload = payloads.first.map(DockDrag.parse), let id = payload.folder,
              let app = settings.folders.first(where: { $0.id == id })?.apps.first(where: { $0.path == payload.path })
        else { return false }
        actions.update { DockLayout.moveOut(app, ofFolder: id, before: target, in: $0) }
        return true
    }

    /// Applies a drop of an app already in the Dock.
    func drop(_ paths: [String], change: @escaping (DockApp, [DockItem]) -> [DockItem]) -> Bool {
        guard let path = paths.first, let dragged = app(at: path) else { return false }
        actions.update { change(dragged, $0) }
        return true
    }

    func app(at path: String) -> DockApp? {
        settings.items.compactMap { item -> DockApp? in
            if case let .app(app) = item, app.path == DockApp.normalizedPath(path) {
                return app
            }
            return nil
        }.first
    }
}
