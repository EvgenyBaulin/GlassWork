import AppKit
import GlassWorkCore
import GlassWorkUI
import SwiftUI

/// The GlassWork icon, the hiding separator and one status item per module.
@MainActor
final class StatusBarController: NSObject, NSMenuItemValidation {
    private unowned let model: AppModel
    private let hub = makeItem(hubName, length: NSStatusItem.squareLength, position: hubPosition)
    private let separator = makeItem(separatorName, length: NSStatusItem.variableLength, position: separatorPosition)
    private var items: [ModuleID: ModuleItem] = [:]
    private var barOrder: [ModuleID] = []
    /// Left of `separator`: what is dragged left of it stays hidden when the bar opens.
    private let alwaysHiddenSeparator = makeItem(
        alwaysHiddenName,
        length: NSStatusItem.variableLength,
        position: alwaysHiddenPosition
    )
    private let hidden = HiddenBarDriver()
    private lazy var separatorFit = SeparatorFitter(item: separator, thin: Self.separatorLength)
    private lazy var alwaysHiddenFit = SeparatorFitter(item: alwaysHiddenSeparator, thin: Self.separatorLength)
    private var fitObservers: [NSObjectProtocol] = []
    private let separatorMark = PassThroughImageView()
    private lazy var separatorMarkWidth = separatorMark.widthAnchor.constraint(equalToConstant: Self.separatorLength)
    private var isCollapsed = false
    /// How many items are hidden, shown on the separator while they are. Nil when not shown or not known.
    private var hiddenCount: Int?
    private lazy var watcher = HiddenBarWatcher(model: model, bar: self)
    private lazy var search = MenuBarSearchController(
        model: model,
        geometry: { [weak self] in self?.searchGeometry() ?? .init() },
        reveal: { [weak self] all in self?.hidden.reveal(includingAlwaysHidden: all) }
    )
    private var hiding = HidingSettings.off
    /// The second bar under the menu bar that a click on ‹ opens.
    private(set) lazy var hiddenBar = HiddenBarController(app: model, bar: self)
    private var appliedLayout: HiddenBarLayout?
    private lazy var seconds = SecondTicker { [weak self] modules in
        for module in modules {
            self?.items[module]?.refresh()
        }
    }

    private static let separatorLength: CGFloat = 16
    private static let hubName = "GlassWorkHub"
    private static let separatorName = "GlassWorkSeparator"
    private static let alwaysHiddenName = "GlassWorkAlwaysHiddenSeparator"
    /// Positions count from the right edge and macOS keeps its own items at about 170 and up, in the same
    /// units. Starting at the very right puts those items left of the separator, so hiding covers them
    /// without moving anything of theirs. The clock and Control Center stay to the right of everything.
    private static let hubPosition: CGFloat = 0
    private static let separatorPosition: CGFloat = 1
    /// Far to the left, so nothing starts out left of it: macOS items and modules stay in the hidden section
    /// until the user ⌘-drags them across.
    private static let alwaysHiddenPosition: CGFloat = 800

    var hubButton: NSStatusBarButton? {
        hub.button
    }

    /// The menu bar button of a module, nil when it is not in the menu bar.
    func button(for module: ModuleID) -> NSStatusBarButton? {
        items[module]?.button
    }

    init(model: AppModel) {
        self.model = model
        super.init()
        configureHub()
        configureSeparator()
        configureAlwaysHiddenSeparator()
        hidden.placement = { [weak self] in self?.separatorPlacement() }
        hidden.onChange = { [weak self] machine in self?.applyLayout(machine) }
        MenuBarAllowanceReader.hubWindow = { [weak self] in self?.hub.button?.window }
        observeFit()
    }

    func apply(_ settings: AppSettings) {
        let turnedOn = settings.hiding.isEnabled && !hiding.isEnabled
        let alwaysHiddenOn = settings.hiding.isEnabled && settings.hiding.hasAlwaysHidden
        let alwaysHiddenTurnedOn = alwaysHiddenOn && !(hiding.isEnabled && hiding.hasAlwaysHidden)
        hiding = settings.hiding
        if turnedOn {
            // macOS forgets the position of an item that was not visible.
            Self.seedPosition(Self.separatorName, Self.separatorPosition)
        }
        if alwaysHiddenTurnedOn {
            Self.seedPosition(Self.alwaysHiddenName, Self.alwaysHiddenPosition)
        }
        separator.isVisible = settings.hiding.isEnabled
        alwaysHiddenSeparator.isVisible = alwaysHiddenOn
        hidden.configure(settings.hiding)
        hiddenBar.apply(settings.hiding)
        watcher.apply(settings.hiding)
        model.shortcuts.setActive(.hiddenBar, settings.hiding.isEnabled)

        let wanted = settings.modules.filter { $0.id.isAvailable && $0.mode == .menuBar }
        for id in items.keys where !wanted.contains(where: { $0.id == id }) {
            items.removeValue(forKey: id)?.remove()
        }
        let order = wanted.map(\.id)
        let isReordered = AppSettings.isReordered(from: barOrder, to: order)
        barOrder = order
        if isReordered {
            // macOS reads a saved position only when an item is created.
            items.values.forEach { $0.remove() }
            items = [:]
        }
        // Position is measured from the right edge, so the last module in settings goes closest to it.
        for (index, setting) in wanted.reversed().enumerated() {
            if isReordered {
                Self.setPosition(for: setting.id, slot: index)
            } else {
                Self.suggestPosition(for: setting.id, slot: index)
            }
            if let item = items[setting.id] {
                item.update(style: setting.style, numbers: settings.numberStyle, options: setting.options)
            } else {
                items[setting.id] = ModuleItem(setting: setting, numbers: settings.numberStyle, model: model)
            }
        }
        seconds.follow(Set(wanted.map(\.id)))
    }

    func refreshItems() {
        items.values.forEach { $0.refresh() }
    }

    /// The language changed: the items are drawn again, as their width can change too, and the tips rewritten.
    func relocalize() {
        items.values.forEach { $0.relocalize() }
        refreshSeparatorMark()
        configureAlwaysHiddenTip()
    }

    /// Only our visible status items on the island's display can constrain its right wing.
    func leftmostItemX(on screen: NSScreen) -> CGFloat? {
        // A wide separator is empty room, not an item in the way.
        let separators = [
            separatorFit.isWide ? nil : separator.button?.window,
            alwaysHiddenFit.isWide ? nil : alwaysHiddenSeparator.button?.window,
        ]
        let windows = [hub.button?.window] + separators + items.values.map(\.window)
        return windows.compactMap { window -> CGFloat? in
            guard let window, window.isVisible, window.screen == screen,
                  window.frame.minX >= screen.frame.midX, window.frame.width < screen.frame.width else { return nil }
            return window.frame.minX
        }.min()
    }

    func owns(_ window: NSWindow) -> Bool {
        window === hub.button?.window || window === separator.button?.window
            || window === alwaysHiddenSeparator.button?.window
            || items.values.contains { $0.window === window }
    }

    private static func makeItem(_ name: String, length: CGFloat, position: CGFloat) -> NSStatusItem {
        seedPosition(name, position)
        let item = NSStatusBar.system.statusItem(withLength: length)
        item.autosaveName = name
        return item
    }

    /// Seeds macOS's saved position for a new item. ⌘-dragged items keep the place the user gave them.
    private static func seedPosition(_ name: String, _ position: CGFloat) {
        let key = "NSStatusItem Preferred Position \(name)"
        guard UserDefaults.standard.object(forKey: key) == nil else { return }
        UserDefaults.standard.set(position, forKey: key)
    }

    private static func suggestPosition(for module: ModuleID, slot: Int) {
        seedPosition("GlassWork-\(module.rawValue)", firstSlot + CGFloat(slot) * slotWidth)
    }

    /// A new order from Settings wins over where the item was ⌘-dragged to.
    private static func setPosition(for module: ModuleID, slot: Int) {
        let key = "NSStatusItem Preferred Position GlassWork-\(module.rawValue)"
        UserDefaults.standard.set(firstSlot + CGFloat(slot) * slotWidth, forKey: key)
    }

    private static let firstSlot: CGFloat = 400
    private static let slotWidth: CGFloat = 2

    /// Shows hidden items and hides them again after the configured delay.
    func revealHidden() {
        hidden.revealIfCollapsed()
    }

    /// Shows the hidden items for `seconds` because something in them is worth a look.
    func peekHidden(seconds: Int) {
        hidden.peek(seconds: seconds)
    }

    /// After every reading of the monitor: the battery, the VPN and the calendar may call for a look.
    func checkPeeks() {
        watcher.check()
    }

    /// The number drawn on the separator while items are hidden. Nil draws none.
    func showHiddenCount(_ count: Int?) {
        guard count != hiddenCount else { return }
        hiddenCount = count
        refreshSeparatorMark()
    }

    /// The shortcut. Option held, which the shortcut itself does not use, also opens the always-hidden section.
    func toggleHidden(option: Bool) {
        model.closePanels()
        openOrCollapse(option: option)
    }

    /// Collapsed, ‹ opens the Hidden Bar. Opened in the menu bar itself (by hover or the Hub), it hides again.
    private func openOrCollapse(option: Bool) {
        if hidden.machine.isCollapsed {
            hiddenBar.toggle(option: option)
        } else {
            hiddenBar.close()
            hidden.collapse()
        }
    }

    /// The shortcut, and the separator's menu.
    func showSearch() {
        search.toggle()
    }

    /// Where the hiding separators are, in the same coordinates as other apps' menu bar items. Nil when not in use.
    private func searchGeometry() -> MenuBarSearchController.Geometry {
        func edge(_ item: NSStatusItem) -> Double? {
            guard item.isVisible, let window = item.button?.window else { return nil }
            return Double(window.frame.maxX)
        }
        return .init(separatorMaxX: edge(separator), alwaysHiddenMaxX: edge(alwaysHiddenSeparator))
    }

    private func configureHub() {
        guard let button = hub.button else { return }
        button.image = NSImage(systemSymbolName: "square.grid.2x2", accessibilityDescription: "GlassWork")
        button.target = self
        button.action = #selector(hubClicked)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    private func configureSeparator() {
        guard let button = separator.button else { return }
        button.target = self
        button.action = #selector(separatorClicked)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        separator.length = Self.separatorLength
        // Not the button's own image: that is centred, and the mark has to stay at the right end when the
        // separator widens to hide what is left of it.
        separatorMark.translatesAutoresizingMaskIntoConstraints = false
        button.addSubview(separatorMark)
        NSLayoutConstraint.activate([
            separatorMark.trailingAnchor.constraint(equalTo: button.trailingAnchor),
            separatorMarkWidth,
            separatorMark.centerYAnchor.constraint(equalTo: button.centerYAnchor),
        ])
        setSeparatorMark(HiddenBarMark.hide, count: nil)
    }

    private func setSeparatorMark(_ symbol: String?, count: String?) {
        let image = SeparatorMarkImage.make(symbol: symbol, count: count)
        image?.isTemplate = true
        separatorMark.image = image
        separatorMarkWidth.constant = max(Self.separatorLength, ceil(image?.size.width ?? 0) + 2)
        // Read by VoiceOver and by the menu bar search, as the button's own image was.
        separator.button?.setAccessibilityLabel(isCollapsed ? loc("Show hidden items") : loc("Hide items"))
        separator.button?.setAccessibilityValue(count)
        // The tip says what a click does now: show what is hidden, or hide it again.
        separator.button?.toolTip = isCollapsed
            ? loc("Click to show the hidden items. Hold ⌘ and drag an item across this mark to choose.")
            : loc("Click to hide the items left of this mark. Hold ⌘ and drag an item across it to choose.")
    }

    /// Open, the arrow hides the items again. Collapsed, it shows them, except on macOS 27, where the menu
    /// bar's own double chevron does that.
    private func refreshSeparatorMark() {
        let systemDrawsMark = ProcessInfo.processInfo.isOperatingSystemAtLeast(
            OperatingSystemVersion(majorVersion: 27, minorVersion: 0, patchVersion: 0)
        )
        setSeparatorMark(
            HiddenBarMark.symbol(isCollapsed: isCollapsed, systemDrawsMark: systemDrawsMark),
            count: HiddenBarMark.count(hiddenCount, isCollapsed: isCollapsed)
        )
    }

    @objc private func hubClicked() {
        if NSApp.currentEvent?.type == .rightMouseUp {
            showMenu()
        } else {
            model.toggleHub()
        }
    }

    private func configureAlwaysHiddenSeparator() {
        guard let button = alwaysHiddenSeparator.button else { return }
        configureAlwaysHiddenTip()
        alwaysHiddenSeparator.length = Self.separatorLength
        button.image = NSImage(systemSymbolName: "chevron.left.2", accessibilityDescription: nil)
        alwaysHiddenSeparator.isVisible = false
    }

    private func configureAlwaysHiddenTip() {
        alwaysHiddenSeparator.button?.toolTip = loc(
            "Items dragged left of this mark stay hidden. Option-click ‹ to show them."
        )
    }

    /// A wide separator is mostly empty room: only its mark at the right end answers a click.
    private var clickIsOnSeparatorMark: Bool {
        // Without its mark the separator is only empty room.
        guard separatorMark.image != nil else { return false }
        guard separatorFit.isWide, let button = separator.button, let event = NSApp.currentEvent,
              event.window === button.window else { return true }
        let point = button.convert(event.locationInWindow, from: nil)
        return point.x >= button.bounds.maxX - separatorMarkWidth.constant - 12
    }

    @objc private func separatorClicked() {
        // The menu (search) answers anywhere on the separator; a plain click only on its mark.
        if NSApp.currentEvent?.type == .rightMouseUp {
            showSeparatorMenu()
            return
        }
        guard clickIsOnSeparatorMark else { return }
        model.closePanels()
        openOrCollapse(option: NSApp.currentEvent?.modifierFlags.contains(.option) == true)
    }

    private func applyLayout(_ machine: HiddenBarMachine) {
        let layout = machine.layout
        guard layout != appliedLayout else { return }
        appliedLayout = layout
        separatorFit.set(layout.separator)
        alwaysHiddenFit.set(layout.alwaysHidden ?? .thin)
        let collapsed = machine.isCollapsed && !isCollapsed
        isCollapsed = machine.isCollapsed
        refreshSeparatorMark()
        if collapsed {
            // What is hidden may have changed while the items were shown.
            watcher.readSoon()
        }
    }

    /// A wide separator is sized to the room it has, and that room changes with the displays and, where the
    /// app menus reach the status items, with the app in front.
    private func observeFit() {
        let screens = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.separatorFit.refit()
                self?.alwaysHiddenFit.refit()
            }
        }
        let front = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.recheckFitSoon() }
        }
        fitObservers = [screens, front]
    }

    private func recheckFitSoon() {
        Task { [weak self] in
            // The menu bar lays out for the new app first.
            try? await Task.sleep(for: .milliseconds(500))
            self?.separatorFit.recheck()
            self?.alwaysHiddenFit.recheck()
        }
    }

    private func separatorPlacement() -> HiddenBarDriver.Placement? {
        guard let window = separator.button?.window, let screen = window.screen ?? NSScreen.main else { return nil }
        let barHeight = max(NSStatusBar.system.thickness, screen.frame.maxY - screen.visibleFrame.maxY)
        return HiddenBarDriver.Placement(
            separatorMaxX: window.frame.maxX,
            screenMaxY: screen.frame.maxY,
            barHeight: barHeight
        )
    }

    private func showSeparatorMenu() {
        let menu = NSMenu()
        menu.addItem(withTitle: loc("Search menu bar items"), action: #selector(searchFromMenu), keyEquivalent: "")
            .target = self
        separator.menu = menu
        separator.button?.performClick(nil)
        separator.menu = nil
    }

    @objc private func searchFromMenu() {
        search.show()
    }

    private func showMenu() {
        let menu = NSMenu()
        let open = menu.addItem(withTitle: loc("Open GlassWork"), action: #selector(openMainWindow), keyEquivalent: "")
        open.target = self
        menu.addItem(withTitle: loc("Settings…"), action: #selector(openSettings), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        addPauseItems(to: menu)
        menu.addItem(.separator())
        menu.addItem(withTitle: loc("About GlassWork"), action: #selector(showAbout), keyEquivalent: "").target = self
        let updates = menu.addItem(
            withTitle: loc("Check for Updates…"), action: #selector(checkForUpdates), keyEquivalent: ""
        )
        updates.target = self
        menu.addItem(withTitle: loc("Quit GlassWork"), action: #selector(quit), keyEquivalent: "q").target = self
        hub.menu = menu
        hub.button?.performClick(nil)
        hub.menu = nil
    }

    private func addPauseItems(to menu: NSMenu) {
        let pause = model.updatePause
        if pause.isPaused {
            let state = pause.pausedUntil.map { loc("Paused until \(Self.pauseEnd($0))") } ?? loc("Paused")
            let line = menu.addItem(withTitle: state, action: nil, keyEquivalent: "")
            line.isEnabled = false
            menu.addItem(withTitle: loc("Resume"), action: #selector(resumeUpdates), keyEquivalent: "").target = self
            return
        }
        let parent = menu.addItem(withTitle: loc("Pause updates"), action: nil, keyEquivalent: "")
        let submenu = NSMenu()
        for (index, duration) in UpdatePause.allCases.enumerated() {
            let title = switch duration {
            case .fifteenMinutes: loc("15 minutes")
            case .oneHour: loc("1 hour")
            case .untilTomorrow: loc("Until tomorrow")
            case .indefinitely: loc("Indefinitely")
            }
            let item = submenu.addItem(withTitle: title, action: #selector(pauseUpdates(_:)), keyEquivalent: "")
            item.target = self
            item.tag = index
        }
        parent.submenu = submenu
    }

    /// The time alone for today, with the day added when the pause runs past midnight.
    private static func pauseEnd(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) {
            return date.timeText
        }
        return date.dateTimeText
    }

    @objc private func pauseUpdates(_ sender: NSMenuItem) {
        guard UpdatePause.allCases.indices.contains(sender.tag) else { return }
        model.updatePause.pause(UpdatePause.allCases[sender.tag])
    }

    @objc private func resumeUpdates() {
        model.updatePause.resume()
    }

    @objc private func showAbout() {
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(nil)
    }

    @objc private func checkForUpdates() {
        model.updates.checkNow()
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        menuItem.action != #selector(checkForUpdates) || model.updates.canCheck
    }

    @objc private func openMainWindow() {
        model.showMainWindow()
    }

    @objc private func openSettings() {
        model.showSettings()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}

/// What the Hidden Bar needs of the menu bar: where the separators are, opening and closing it, this app's items.
extension StatusBarController {
    struct HiddenGeometry {
        var separator: CGRect?
        var alwaysHidden: CGRect?
        var hub: CGRect?
    }

    var isHiddenCollapsed: Bool {
        hidden.machine.isCollapsed
    }

    var separatorWindowFrame: CGRect? {
        separator.button?.window?.frame
    }

    /// Opens the menu bar itself so hidden items are on screen. `all` opens the always-hidden section too.
    func expandHidden(all: Bool) {
        hidden.reveal(includingAlwaysHidden: all)
    }

    func collapseHidden() {
        hidden.collapse()
    }

    func holdHiddenOpen(_ isHeld: Bool) {
        hidden.isHeldOpen = isHeld
    }

    /// The separators and the GlassWork icon in top-left screen coordinates. Collapsed, the always-hidden
    /// separator is out of sight with everything else, so its place says nothing.
    func hiddenGeometry() -> HiddenGeometry {
        func frame(_ item: NSStatusItem) -> CGRect? {
            guard item.isVisible, let window = item.button?.window else { return nil }
            return MenuBarSpace.flipped(window.frame)
        }
        return HiddenGeometry(
            separator: frame(separator),
            alwaysHidden: hidden.machine.isCollapsed ? nil : frame(alwaysHiddenSeparator),
            hub: frame(hub)
        )
    }

    /// This app's module items, described as other apps' items are. One the menu bar left out has no place.
    func ownEntries() -> [MenuBarEntry] {
        let pid = ProcessInfo.processInfo.processIdentifier
        let modules = items.keys.sorted { $0.rawValue < $1.rawValue }
        return modules.enumerated().map { index, module in
            let window = items[module]?.window
            let shown = window.flatMap { window -> CGRect? in
                let middle = CGPoint(x: window.frame.midX, y: window.frame.midY)
                guard window.isVisible, NSScreen.screens.contains(where: { $0.frame.contains(middle) }) else {
                    return nil
                }
                return MenuBarSpace.flipped(window.frame)
            }
            var entry = MenuBarEntry(
                pid: pid,
                index: index,
                appName: "GlassWork",
                title: module.title,
                minX: shown.map { Double($0.minX) } ?? -.infinity,
                width: shown.map { Double($0.width) } ?? 0
            )
            entry.minY = shown.map { Double($0.minY) } ?? 0
            entry.height = shown.map { Double($0.height) } ?? 0
            entry.bundleID = Bundle.main.bundleIdentifier
            entry.identifier = Self.ownIdentifierPrefix + module.rawValue
            return entry
        }
    }

    /// Opens a module's own panel from the Hidden Bar, as a click on its item does.
    func pressOwn(_ identifier: String?) -> Bool {
        guard let identifier, identifier.hasPrefix(Self.ownIdentifierPrefix),
              let module = ModuleID(rawValue: String(identifier.dropFirst(Self.ownIdentifierPrefix.count))),
              let button = items[module]?.button
        else { return false }
        button.performClick(nil)
        return true
    }

    fileprivate static let ownIdentifierPrefix = "GlassWork-"
}

/// The separator's mark.
private enum SeparatorMarkImage {
    /// The double chevron with the count of hidden items before it, drawn in one colour so the menu bar tints
    /// both as it tints its own marks.
    static func make(symbol: String?, count: String?) -> NSImage? {
        let chevron = symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }
        guard let count else { return chevron }
        let text = NSAttributedString(string: count, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold),
            .foregroundColor: NSColor.black,
        ])
        let textSize = text.size()
        let textWidth = ceil(textSize.width)
        let chevronSize = chevron?.size ?? .zero
        let gap: CGFloat = chevron == nil ? 0 : 2
        let height = max(ceil(textSize.height), chevronSize.height)
        let size = NSSize(width: textWidth + gap + chevronSize.width, height: height)
        return NSImage(size: size, flipped: false) { _ in
            text.draw(at: NSPoint(x: 0, y: (height - textSize.height) / 2))
            chevron?.draw(in: NSRect(
                x: textWidth + gap,
                y: (height - chevronSize.height) / 2,
                width: chevronSize.width,
                height: chevronSize.height
            ))
            return true
        }
    }
}
