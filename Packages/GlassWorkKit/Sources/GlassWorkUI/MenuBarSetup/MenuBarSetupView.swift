import GlassWorkCore
import SwiftUI

/// Menu Bar → Items: the live menu bar on top, where each module lives on the left (In bar, In list, Off),
/// and the chosen module on the right. Dragging a row or a menu bar item moves it.
public struct MenuBarSetupView: View {
    private let store: SettingsStore
    private let monitor: SystemMonitor
    private let now: Date?
    private let openOptions: (ModuleID) -> Void
    private let didMove: (String) -> Void
    @Binding private var selection: ModuleID?
    @State private var showsOff: Bool
    @Environment(\.hardware) private var hardware

    public init(
        store: SettingsStore,
        monitor: SystemMonitor,
        selection: Binding<ModuleID?>,
        showsOff: Bool = false,
        now: Date? = nil,
        openOptions: @escaping (ModuleID) -> Void,
        didMove: @escaping (String) -> Void = { _ in }
    ) {
        self.store = store
        self.monitor = monitor
        self.now = now
        _selection = selection
        _showsOff = State(initialValue: showsOff)
        self.openOptions = openOptions
        self.didMove = didMove
    }

    private var modules: [ModuleSettings] {
        store.settings.modules.filter { $0.id.isAvailable(on: hardware) }
    }

    private func modules(_ mode: ModuleMode) -> [ModuleSettings] {
        modules.filter { $0.mode == mode }
    }

    private var selected: ModuleSettings? {
        let id = selection ?? modules(.menuBar).first?.id ?? modules.first?.id
        return modules.first { $0.id == id }
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                MenuBarBanner(
                    store: store,
                    monitor: monitor,
                    modules: modules,
                    now: now,
                    selected: selected?.id,
                    message: loc("Your menu bar, live. Drag icons here or between the groups below."),
                    restore: restoreLayout,
                    select: { selection = $0 },
                    drop: { move($0, to: .menuBar, before: $1) }
                )
                HStack(alignment: .top, spacing: 12) {
                    VStack(spacing: 8) {
                        group(.menuBar, title: loc("In menu bar"), note: loc("Always visible"))
                        group(.hubOnly, title: loc("In list"), note: loc("One click away"))
                        offGroup
                    }
                    .frame(width: 328)
                    if let selected {
                        MenuBarItemCard(
                            setting: selected,
                            store: store,
                            monitor: monitor,
                            openOptions: { openOptions(selected.id) },
                            didMove: didMove
                        )
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    /// Puts the order back and says so, with Undo. Nothing is said when nothing moved: Undo would then take back
    /// an earlier change.
    private func restoreLayout() {
        let before = store.settings.modules
        store.update { $0.resetModuleOrder() }
        if store.settings.modules != before {
            didMove(loc("Layout restored"))
        }
    }

    // MARK: Groups

    private func group(_ mode: ModuleMode, title: String, note: String) -> some View {
        VStack(spacing: 0) {
            MenuBarGroupHeader(title: title, count: modules(mode).count, note: note)
            KeyboardNavigationRows(modules(mode), activate: { selection = $0.id }) { row($0, in: mode) }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .setupCard()
        .dropDestination(for: String.self) { ids, _ in move(ids, to: mode, before: nil) }
    }

    private var offGroup: some View {
        VStack(spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.15)) { showsOff.toggle() }
            } label: {
                MenuBarOffHeader(count: modules(.off).count, isOpen: showsOff)
            }
            .buttonStyle(.plain)
            if showsOff {
                KeyboardNavigationRows(modules(.off), activate: { selection = $0.id }) { row($0, in: .off) }
                    .padding(.bottom, 4)
            }
        }
        .padding(.horizontal, showsOff ? 6 : 0)
        .setupCard()
        .dropDestination(for: String.self) { ids, _ in move(ids, to: .off, before: nil) }
    }

    private func row(_ setting: ModuleSettings, in mode: ModuleMode) -> some View {
        MenuBarModuleRow(
            module: setting.id,
            value: ItemContent.content(
                setting.id,
                monitor: monitor,
                style: store.settings.numberStyle,
                options: setting.options
            ).figure,
            isSelected: setting.id == selected?.id,
            select: { selection = setting.id },
            drop: { move($0, to: mode, before: setting.id) }
        )
    }

    /// Moves dragged modules into a group, in front of a row or at its end.
    private func move(_ ids: [String], to mode: ModuleMode, before target: ModuleID?) -> Bool {
        let moving = ids.compactMap(ModuleID.init(rawValue:))
        guard !moving.isEmpty else { return false }
        store.update { $0.move(moving, to: mode, before: target) }
        selection = moving.first
        if let first = moving.first {
            didMove(MenuBarItemCard.movedMessage(first.title, to: mode))
        }
        return true
    }
}

/// "In bar 5 … Always visible".
struct MenuBarGroupHeader: View {
    let title: String
    let count: Int
    let note: String

    var body: some View {
        HStack(spacing: 6) {
            Text(title).font(.system(size: 12, weight: .semibold))
            Text("\(count)").font(.system(size: 11.5)).foregroundStyle(.primary.opacity(0.45))
            Spacer(minLength: 0)
            Text(note).font(.system(size: 11)).foregroundStyle(SetupStyle.note)
        }
        .frame(height: 26)
        .padding(.horizontal, 6)
    }
}

/// The folded "Off" group.
struct MenuBarOffHeader: View {
    let count: Int
    let isOpen: Bool

    var body: some View {
        HStack(spacing: 6) {
            Text(loc("Off")).font(.system(size: 12, weight: .semibold))
            Text("\(count)").font(.system(size: 11.5)).foregroundStyle(.primary.opacity(0.45))
            Spacer(minLength: 0)
            Text(loc("Modules not in use")).font(.system(size: 11)).foregroundStyle(SetupStyle.note)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .rotationEffect(.degrees(isOpen ? 90 : 0))
                .accessibilityHidden(true)
        }
        .frame(height: 34)
        .padding(.horizontal, 12)
        .contentShape(.rect)
    }
}

/// One module in a group: grip, tile, name and what it shows now. It drags, and takes a drop in front of it.
struct MenuBarModuleRow: View {
    let module: ModuleID
    let value: String
    let isSelected: Bool
    let select: () -> Void
    let drop: ([String]) -> Bool
    @State private var isTargeted = false

    var body: some View {
        HStack(spacing: 7) {
            SetupAsset("MenuBarGrip", width: 12)
                .opacity(isSelected ? 0.7 : 1)
            ModuleIcon(module, size: 18)
                .overlay {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 4.5).strokeBorder(.white.opacity(0.7), lineWidth: 1)
                    }
                }
            Text(module.title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(isSelected ? Color.white : Color.primary)
                .lineLimit(1)
            Spacer(minLength: 0)
            Text(value == "—" ? "" : value)
                .font(.system(size: 11.5))
                .foregroundStyle(isSelected ? Color.white.opacity(0.9) : SetupStyle.note)
                .lineLimit(1)
        }
        .padding(.leading, 4)
        .padding(.trailing, 8)
        .frame(height: 26)
        .background(isSelected ? SetupStyle.selection : .clear, in: .rect(cornerRadius: 6))
        .overlay {
            if isTargeted {
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(Palette.blue, style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
            }
        }
        .contentShape(.rect)
        .onTapGesture(perform: select)
        .draggable(module.rawValue)
        .dropDestination(for: String.self, action: { ids, _ in drop(ids) }, isTargeted: { isTargeted = $0 })
    }
}

/// The top strip: a copy of the menu bar over the wallpaper colours, and one line about it.
struct MenuBarBanner: View {
    let store: SettingsStore
    let monitor: SystemMonitor
    let modules: [ModuleSettings]
    var now: Date?
    var selected: ModuleID?
    /// Nil leaves out the line under the bar, as in the welcome, which has its own text.
    var message: String?
    var restore: (() -> Void)?
    var select: (ModuleID) -> Void = { _ in }
    var drop: ([String], ModuleID?) -> Bool = { _, _ in false }
    /// Circles the GlassWork icon, to show where to click.
    var highlightsGlassWork = false
    /// Made-up items drawn instead of the live ones, for the welcome's picture.
    var samples: [MenuBarSample] = []
    /// A line under the bar with an arrow up to the circled icon.
    var caption: String?
    /// The arrow that hides menu bar items, with the count of hidden ones if it shows one. Nil draws none.
    var toggleMark: MenuBarToggleMark?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.locale) private var locale
    @Environment(\.timeZone) private var timeZone

    private var barModules: [ModuleSettings] {
        modules.filter { $0.mode == .menuBar }
    }

    var body: some View {
        if let caption {
            captioned(caption)
        } else {
            bar
        }
    }

    private func captioned(_ caption: String) -> some View {
        let font = NSFont.systemFont(ofSize: 12, weight: .medium)
        let textWidth = ceil((caption as NSString).size(withAttributes: [.font: font]).width)
        return VStack(spacing: 0) {
            bar
            Color.clear.frame(height: 34)
        }
        .overlayPreferenceValue(GlassWorkIconBounds.self) { anchor in
            GeometryReader { space in
                if let anchor {
                    let icon = space[anchor].midX
                    let half = textWidth / 2
                    Image(systemName: "arrow.up")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Palette.orange)
                        .position(x: icon, y: space.size.height - 26)
                    Text(caption)
                        .font(.system(size: 12, weight: .medium))
                        .fixedSize()
                        .position(
                            x: min(max(icon, half), space.size.width - half),
                            y: space.size.height - 8
                        )
                }
            }
        }
    }

    private var bar: some View {
        // Alone, the bar sits in the middle, which leaves room for the circle around the GlassWork icon.
        ZStack(alignment: message == nil ? .center : .top) {
            SetupWallpaper(angle: 172.31036528594387)
            VStack(spacing: 0) {
                strip
                if let message {
                    HStack {
                        Text(message)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.primary.opacity(0.85))
                        Spacer(minLength: 0)
                        if let restore {
                            Button(loc("Restore layout"), action: restore)
                                .buttonStyle(.plain)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.primary.opacity(0.7))
                        }
                    }
                    .padding(.horizontal, 14)
                    .frame(maxHeight: .infinity)
                }
            }
        }
        .frame(height: message == nil ? 44 : 64)
        .clipShape(.rect(cornerRadius: 10))
    }

    private var strip: some View {
        HStack(spacing: 0) {
            Spacer(minLength: 0)
            HStack(spacing: 2) {
                ForEach(samples) { sample in
                    MenuBarItemPreview(
                        module: sample.id,
                        style: .figure,
                        content: sample.content,
                        numbers: store.settings.numberStyle,
                        monitor: monitor
                    )
                    .padding(.horizontal, 2)
                }
                ForEach(barModules) { setting in
                    MenuBarItemView(
                        module: setting.id,
                        style: setting.style,
                        numbers: store.settings.numberStyle,
                        options: setting.options,
                        monitor: monitor
                    )
                    .padding(.horizontal, 2)
                    .background(
                        setting.id == selected ? SetupStyle.activeItem : .clear,
                        in: .rect(cornerRadius: 5)
                    )
                    .contentShape(.rect)
                    .onTapGesture { select(setting.id) }
                    .draggable(setting.id.rawValue)
                    .dropDestination(for: String.self) { ids, _ in drop(ids, setting.id) }
                }
            }
            if let toggleMark {
                HStack(spacing: 2) {
                    if let count = toggleMark.count {
                        Text(count).font(.system(size: 11, weight: .semibold))
                    }
                    Image(systemName: HiddenBarMark.symbol(isCollapsed: true)).font(.system(
                        size: 12,
                        weight: .semibold
                    ))
                }
                .padding(.leading, 8)
            }
            glassWorkControl
                .overlay {
                    if highlightsGlassWork {
                        RoundedRectangle(cornerRadius: 9).strokeBorder(Palette.orange, lineWidth: 2).padding(-3)
                    }
                }
                .anchorPreference(key: GlassWorkIconBounds.self, value: .bounds) { $0 }
                .padding(.leading, 6)
            SetupAsset("MenuBarControlCentre", width: 13.625, height: 9.875)
                .frame(width: 15, height: 15)
                .padding(.leading, 8)
            Group {
                if let now {
                    Text(clock(now))
                } else {
                    TimelineView(.everyMinute) { context in
                        Text(clock(context.date))
                    }
                }
            }
            .font(.system(size: 13, weight: .medium))
            .padding(.leading, 14)
        }
        .padding(.trailing, 15)
        .frame(height: 24)
        .background(scheme == .dark ? Color.black.opacity(0.25) : Color.white.opacity(0.45))
        .foregroundStyle(.primary)
    }

    /// Like the clock of the menu bar: "Mon 2 Nov  9:41".
    private func clock(_ date: Date) -> String {
        let day = DateFormatter()
        day.locale = locale
        day.timeZone = timeZone
        day.dateFormat = "EEE d MMM"
        var format = Date.FormatStyle.dateTime.hour().minute().locale(locale)
        format.timeZone = timeZone
        let time = date.formatted(format)
        return "\(day.string(from: date).replacingOccurrences(of: ",", with: ""))  \(time)"
    }

    /// The GlassWork icon as the real status item draws it: the same symbol and no number.
    private var glassWorkControl: some View {
        Image(systemName: "square.grid.2x2")
            .font(.system(size: 14))
            .frame(width: 26, height: 22)
    }
}

/// One made-up menu bar item of the welcome's picture.
struct MenuBarSample: Identifiable {
    let id: ModuleID
    let content: ItemContent

    init(_ id: ModuleID, _ content: ItemContent) {
        self.id = id
        self.content = content
    }
}

/// The hiding arrow as the picture shows it.
struct MenuBarToggleMark {
    var count: String?
}

/// Where the GlassWork icon is, for the arrow under it.
private struct GlassWorkIconBounds: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
    }
}
