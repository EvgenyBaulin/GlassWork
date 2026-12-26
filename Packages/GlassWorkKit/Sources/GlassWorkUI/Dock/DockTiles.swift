import GlassWorkCore
import SwiftUI

/// Sizes change on every pointer move, and asking the system for an icon each time is too slow.
@MainActor
enum DockIcons {
    static func icon(for path: String, size: CGFloat) -> NSImage {
        IconCache.shared.image(for: "workspace-file:\(path)", size: size, resample: false) {
            NSWorkspace.shared.icon(forFile: path)
        } ?? NSImage()
    }
}

struct AppIcon: View {
    let app: DockApp
    let size: CGFloat

    var body: some View {
        Image(nsImage: DockIcons.icon(for: app.path, size: size))
            .resizable()
            .frame(width: size, height: size)
    }
}

/// An icon with its running dot, on the side of the screen's edge.
struct DockIndicated<Icon: View>: View {
    let position: DockPosition
    let isLit: Bool
    @ViewBuilder let icon: Icon

    private var dot: some View {
        Circle().fill(isLit ? Color.primary : .clear).frame(width: 4, height: 4)
    }

    var body: some View {
        switch position {
        case .bottom:
            VStack(spacing: 3) {
                icon
                dot
            }
        case .left:
            HStack(spacing: 3) {
                dot
                icon
            }
        case .right:
            HStack(spacing: 3) {
                icon
                dot
            }
        }
    }
}

/// Jumps until the app is up, away from the screen's edge. Only draws further out, so nothing around it moves.
struct LaunchBounce: ViewModifier {
    let isActive: Bool
    let size: CGFloat
    var position = DockPosition.bottom
    /// A fixed height from 0 to 1 in place of the motion, for snapshots.
    var pose: Double?
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    func body(content: Content) -> some View {
        let height = size * DockBarLayout.bounce
        let isStill = reducesMotion
        let direction = direction
        if isActive {
            content.keyframeAnimator(initialValue: pose ?? 0, repeating: pose == nil) { view, phase in
                let sample = DockLaunchPose(phase: phase, isActive: true, reduceMotion: isStill)
                view
                    .offset(x: height * sample.lift * direction.width, y: height * sample.lift * direction.height)
                    .opacity(sample.opacity)
            } keyframes: { _ in
                KeyframeTrack {
                    CubicKeyframe(1, duration: 0.26, startVelocity: 3, endVelocity: 0)
                    CubicKeyframe(0, duration: 0.26, startVelocity: 0, endVelocity: -3)
                    LinearKeyframe(0, duration: 0.08)
                }
            }
        } else {
            content
        }
    }

    private var direction: CGSize {
        switch position {
        case .bottom: CGSize(width: 0, height: -1)
        case .left: CGSize(width: 1, height: 0)
        case .right: CGSize(width: -1, height: 0)
        }
    }
}

struct AppTile: View {
    let app: DockApp
    let size: CGFloat
    let isRunning: Bool
    var isLaunching = false
    var showsIndicator = true
    var position = DockPosition.bottom
    var pose: Double?
    var tile = DockTileState()
    /// A fixed pulse from 0 to 1 in place of the motion, for snapshots.
    var pulse: Double?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            DockIndicated(position: position, isLit: showsIndicator && (isRunning || isLaunching)) {
                AppIcon(app: app, size: size)
                    .modifier(DockTileDecoration(state: tile, size: size, pulse: pulse))
                    .modifier(LaunchBounce(isActive: isLaunching, size: size, position: position, pose: pose))
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(app.name)
        .accessibilityValue(DockAccessibility.value(isRunning: isRunning, state: tile))
    }
}

/// What VoiceOver reads after an app tile's name: whether it runs, is hidden, and what its badge says.
enum DockAccessibility {
    static func value(isRunning: Bool, state: DockTileState) -> String {
        var parts: [String] = []
        if isRunning {
            parts.append(loc("App is running"))
        }
        if state.isHidden {
            parts.append(loc("App is hidden"))
        }
        if let badge = state.badge {
            parts.append(badge)
        }
        if state.minimizedCount > 0 {
            parts.append(loc("Minimized windows: \(state.minimizedCount)"))
        }
        return parts.joined(separator: ", ")
    }
}

/// The system's Trash icon, empty or full. Files dropped on it go to the Trash.
struct TrashTile: View {
    let isFull: Bool
    let size: CGFloat
    var position = DockPosition.bottom
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            DockIndicated(position: position, isLit: false) {
                Image(nsImage: NSImage(named: isFull ? NSImage.trashFullName : NSImage.trashEmptyName) ?? NSImage())
                    .resizable()
                    .interpolation(.high)
                    .frame(width: size, height: size)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(loc("Trash"))
        .accessibilityValue(isFull ? loc("Full") : loc("Empty"))
    }
}

/// Glass square with a 3×3 grid of the folder's first apps.
struct FolderTile: View {
    let folder: AppFolder
    let size: CGFloat
    let isRunning: Bool
    var isLaunching = false
    var showsIndicator = true
    var position = DockPosition.bottom
    var tile = DockTileState()
    var pulse: Double?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            DockIndicated(position: position, isLit: showsIndicator && (isRunning || isLaunching)) {
                content
                    .frame(width: size, height: size)
                    .background(
                        folder.tint.map { $0.colour.opacity(0.4) } ?? .white.opacity(0.14),
                        in: .rect(cornerRadius: size / 4.5)
                    )
                    .modifier(DockTileDecoration(state: tile, size: size, pulse: pulse))
                    .modifier(LaunchBounce(isActive: isLaunching, size: size, position: position))
            }
        }
        .buttonStyle(.plain)
    }

    /// An emoji wins over a symbol, and both over the grid of apps.
    @ViewBuilder
    private var content: some View {
        if let emoji = folder.emoji {
            Text(emoji).font(.system(size: size * 0.55))
        } else if let symbol = folder.symbol {
            Image(systemName: symbol)
                .font(.system(size: size * 0.5))
                .foregroundStyle(folder.tint?.colour ?? .primary)
        } else {
            let cell = size * 0.24
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(cell), spacing: 2), count: 3), spacing: 2) {
                ForEach(folder.apps.prefix(9)) { AppIcon(app: $0, size: cell) }
            }
        }
    }
}

/// The opened folder above the Dock.
struct FolderCard: View {
    let folder: AppFolder
    let actions: DockActions
    let close: () -> Void
    @State private var name: String
    @State private var query = ""
    @State private var isPickingIcon = false
    @FocusState private var isNaming: Bool
    @FocusState private var isSearching: Bool
    @Environment(\.dockCardRoom) private var room

    init(folder: AppFolder, actions: DockActions, close: @escaping () -> Void) {
        self.folder = folder
        self.actions = actions
        self.close = close
        _name = State(initialValue: folder.name)
    }

    private var apps: [DockApp] {
        folder.sortedApps.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField(loc("Folder name"), text: $name)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15, weight: .semibold))
                    .focused($isNaming)
                    .onSubmit(rename)
                    // A folder just made by a drop or from the menu opens ready to be named.
                    .onAppear { isNaming = folder.apps.isEmpty || folder.name == loc("New Folder") }
                Menu {
                    Picker(loc("Sort by"), selection: sortBinding) {
                        ForEach(FolderSort.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    Button(loc("Icon…")) { isPickingIcon.toggle() }
                    Divider()
                    Button(loc("Ungroup")) {
                        actions.update { DockLayout.ungroup(folder, in: $0) }
                        close()
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
            if isPickingIcon {
                FolderIconPicker(folder: folder, actions: actions)
            }
            if folder.apps.count > 12 {
                TextField(loc("Search"), text: $query).textFieldStyle(.roundedBorder).focused($isSearching)
            }
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(72), spacing: 8), count: 5), spacing: 12) {
                    KeyboardNavigationRows(apps, activate: { app in
                        actions.update { DockLayout.recordLaunch(app, inFolder: folder.id, in: $0) }
                        actions.open(app)
                        close()
                    }) { app in
                        Button {
                            actions.update { DockLayout.recordLaunch(app, inFolder: folder.id, in: $0) }
                            actions.open(app)
                            close()
                        } label: {
                            VStack(spacing: 4) {
                                AppIcon(app: app, size: 52)
                                Text(app.name).font(.system(size: 11)).lineLimit(1)
                            }
                        }
                        .buttonStyle(.plain)
                        // Drag within the card to reorder by hand, or out onto the Dock to take the app out.
                        .draggable(DockDrag.payload(path: app.path, fromFolder: folder.id))
                        .dropDestination(for: String.self) { payloads, _ in
                            reorder(payloads, onto: app)
                        }
                        .contextMenu {
                            DockAppMenu(app: app, actions: actions)
                            Divider()
                            Button(loc("Remove from Folder")) {
                                actions.update { DockLayout.remove(app, from: folder, in: $0) }
                                close()
                            }
                        }
                    }
                }
            }
            .frame(maxHeight: ScreenFit.scrollHeight(design: 300, chrome: 150, room: room))
            if folder.apps.isEmpty {
                Text(loc("Drag apps here"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 72)
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(
                        .secondary,
                        style: StrokeStyle(lineWidth: 1, dash: [5])
                    ))
            }
        }
        .padding(16)
        .frame(width: 430)
        .keyboardListNavigation(
            columns: 5, horizontal: true, searchField: isSearching,
            capturesWindowKeys: !isNaming, onEscape: close
        )
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
        .clipShape(.rect(cornerRadius: 22))
    }

    private var sortBinding: Binding<FolderSort> {
        Binding(
            get: { folder.sort },
            set: { sort in actions.update { DockLayout.sort(folder: folder.id, by: sort, in: $0) } }
        )
    }

    /// Moves an app of this folder into another's place.
    private func reorder(_ payloads: [String], onto target: DockApp) -> Bool {
        guard let payload = payloads.first.map(DockDrag.parse), payload.folder == folder.id,
              let dragged = folder.apps.first(where: { $0.path == payload.path }), dragged != target
        else { return false }
        actions.update { DockLayout.reorder(dragged, onto: target, inFolder: folder.id, in: $0) }
        return true
    }

    private func rename() {
        actions.update { DockLayout.rename(folder: folder.id, to: name, in: $0) }
    }
}

/// Live mini view of a module. Click runs its quick action, press and hold opens its card.
struct WidgetTile: View {
    let module: ModuleID
    let size: CGFloat
    let monitor: SystemMonitor
    var position = DockPosition.bottom
    /// False holds the Breathe circle still, as Reduce Motion does.
    var animates = true
    /// For tests: stands in for the recorded screen time.
    var screenTimeLog: ScreenTimeLog?
    let click: () -> Void
    let hold: () -> Void
    @State private var press = DockPress()
    @Environment(\.panelActions) private var panelActions
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.showsSampleValues) private var showsSampleValues

    /// "3 files": the shelf says what it holds in words, as there is room for them.
    static func shelfCaption(_ count: Int) -> String {
        switch count {
        case 0: loc("Empty")
        case 1: loc("1 file")
        default: loc("\(count) files")
        }
    }

    /// What the tile says under its symbol.
    private func caption(_ content: ItemContent) -> String {
        switch module {
        case .shelf: Self.shelfCaption(monitor.shelf.items.count)
        case .counter: String(CounterState(options: panelActions.moduleOptions(.counter)).value)
        case .screenTime: screenTimeCaption
        case .breathe: loc("Breathe")
        case .updates where content.figure.isEmpty: noUpdatesCaption
        // The number alone: with the unit it is too small to read on a tile.
        case .fans: content.figure.replacing(loc("\(Format.rpm(0)) rpm").dropFirst(), with: "")
        default: systemCaption ?? Self.shortened(content.figure)
        }
    }

    private var noUpdatesCaption: String {
        if monitor.softwareUpdates.store.lastCheckDate != nil {
            return loc("tile.none")
        }
        return showsSampleValues ? "3" : "—"
    }

    /// Whole hours from the first hour on: "2 h 15 min" is too small to read on a tile.
    private var screenTimeCaption: String {
        let summary = ScreenTimeSummary(log: screenTimeLog ?? monitor.activity.screenTime, at: Date())
        guard summary.hasData || showsSampleValues else { return summary.tileText }
        let seconds = summary.hasData ? summary.today : 8100
        return CompactDuration.localized(seconds < 3600 ? seconds : (seconds / 3600).rounded(.down) * 3600)
    }

    /// What Sound and Mic & Camera say; a preview with nothing read yet shows an example level.
    private var systemCaption: String? {
        let caption = DockSystemTileLook.of(module, monitor: monitor)?.caption
        return showsSampleValues && caption == "—" ? "62%" : caption
    }

    /// The menu bar's words that are too long for a tile.
    private static func shortened(_ figure: String) -> String {
        switch figure {
        case loc("Off"): loc("Off (tile)")
        case loc("No note"): loc("Empty")
        default: figure
        }
    }

    /// Only the Sound and Mic & Camera cards read the system's media state.
    private var usesMedia: Bool {
        module == .sound || module == .micCamera
    }

    private var hasSmallCaption: Bool {
        module == .shelf || module == .breathe
    }

    @ViewBuilder
    private var symbol: some View {
        if module == .breathe {
            BreathingTileOrb(size: size * 0.34, animates: animates && !reduceMotion)
        } else {
            let look = DockSystemTileLook.of(module, monitor: monitor)
            Image(systemName: look?.symbol ?? module.symbol).font(.system(size: size * 0.28))
                .foregroundStyle(look?.tint ?? module.tint)
        }
    }

    @ViewBuilder
    private func face(_ content: ItemContent) -> some View {
        if [ModuleID.github, .endpoints, .simulators, .timestamp].contains(module) {
            DockDeveloperTileFace(module: module, size: size, monitor: monitor)
        } else if module == .photoFrame {
            DockPhotoTile(monitor: monitor, size: size)
        } else if module == .mirror {
            DockMirrorTile(size: size)
        } else if DockGlyph.of(module) != nil {
            DockUtilityTileFace(
                module: module,
                size: size,
                passwordLength: PasswordOptions(options: panelActions.moduleOptions(.generator)).length
            )
        } else {
            VStack(spacing: 1) {
                symbol
                Text(caption(content))
                    .font(.system(
                        size: size * (hasSmallCaption ? 0.15 : 0.2),
                        weight: .semibold,
                        design: .rounded
                    ))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    // Long words shrink before they reach the edges of the tile.
                    .padding(.horizontal, size * 0.1)
            }
        }
    }

    var body: some View {
        let options = [.todos, .weather, .worldClocks].contains(module) ? panelActions.moduleOptions(module) : [:]
        var content = ItemContent.content(module, monitor: monitor, style: .compact, options: options)
        if showsSampleValues {
            content.fillSample(module, numbers: .compact, isTile: true)
        }
        return Button {
            if press.released() {
                click()
            }
        } label: {
            DockIndicated(position: position, isLit: false) {
                face(content)
                    .frame(width: size, height: size)
                    .background(.black.opacity(0.28), in: .rect(cornerRadius: size / 4.5))
            }
        }
        .buttonStyle(.plain)
        .simultaneousGesture(LongPressGesture(minimumDuration: DockPress.holdDuration).onEnded { _ in
            press.held()
            hold()
        })
        .onHover { isInside in
            if !isInside {
                press.left()
            }
        }
        .onAppear {
            if usesMedia {
                monitor.media.retain()
            }
        }
        .onDisappear {
            if usesMedia {
                monitor.media.release()
            }
        }
    }
}

/// An app dragged over another app or a folder: the target grows a little and gets a ring, so it is clear that
/// letting go makes a folder or adds to it.
struct DockDropHighlight: ViewModifier {
    let isTargeted: Bool
    let size: CGFloat
    /// Held over long enough that letting go makes a folder: the tile swells and fills.
    var isReady = false

    func body(content: Content) -> some View {
        content
            .scaleEffect(isTargeted ? (isReady ? 1.18 : 1.08) : 1)
            .overlay {
                if isTargeted {
                    RoundedRectangle(cornerRadius: size / 4.5 + 3)
                        .fill(.white.opacity(isReady ? 0.22 : 0))
                        .padding(-3)
                        .frame(width: size, height: size)
                    RoundedRectangle(cornerRadius: size / 4.5 + 3)
                        .strokeBorder(.white.opacity(0.85), lineWidth: 2)
                        .padding(-3)
                        .frame(width: size, height: size)
                }
            }
            .animation(.easeOut(duration: 0.15), value: isTargeted)
            .animation(.easeOut(duration: 0.15), value: isReady)
    }
}

/// Files dropped on an app tile open with that app, when it can open them.
struct DockOpenWithDrop: ViewModifier {
    let app: DockApp
    let id: String
    let size: CGFloat
    @Binding var target: String?
    let actions: DockActions

    func body(content: Content) -> some View {
        content
            .dropDestination(for: URL.self) { urls, _ in
                let files = urls.filter(\.isFileURL)
                guard !files.isEmpty, actions.acceptsFiles(app, files) else { return false }
                actions.openFilesWith(files, app)
                return true
            } isTargeted: { targeted in
                // The drag's own pasteboard says what is coming before it is dropped.
                let files = NSPasteboard(name: .drag)
                    .readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
                let accepts = targeted && !files.isEmpty && actions.acceptsFiles(app, files)
                target = accepts ? id : (target == id ? nil : target)
            }
            .modifier(DockDropHighlight(isTargeted: target == id, size: size))
    }
}
