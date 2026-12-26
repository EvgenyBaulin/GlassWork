import AppKit
import GlassWorkCore
import GlassWorkUI
import Observation
import SwiftUI

/// The GlassWork icon, the hiding separator and one status item per module.
@MainActor
final class StatusBarController: NSObject, NSMenuItemValidation {
    private unowned let model: AppModel
    private var hub = makeHub(at: HiddenBarOrder.hubStart)
    private var items: [ModuleID: ModuleItem] = [:]
    private var barOrder: [ModuleID] = []
    private let hidden = HiddenBarDriver()
    /// The toggle and the two invisible separators: the whole of the hiding feature in the menu bar.
    private lazy var hiddenItems = HiddenBarStatusItems(hubWindow: { [weak self] in self?.hub.button?.window })
    private var isCollapsed = false
    private lazy var watcher = HiddenBarWatcher(model: model, bar: self)

    /// The Hidden Bar's reading of the menu bar stops while the Mac sleeps or is locked.
    func setPaused(_ paused: Bool) {
        watcher.setAsleep(paused)
        secondsPaused = paused
        updateSeconds()
    }

    private lazy var search = MenuBarSearchController(
        model: model,
        geometry: { [weak self] in self?.searchGeometry() ?? .init() },
        reveal: { [weak self] all in self?.hidden.reveal(includingAlwaysHidden: all) }
    )
    /// The second bar under the menu bar, from the toggle's menu.
    private(set) lazy var hiddenBar = HiddenBarController(app: model, bar: self)
    private var appliedLayout: HiddenBarLayout?
    private var secondsPaused = false
    private var watchingSeconds = false
    private lazy var seconds = SecondTicker { [weak self] modules in
        for module in modules {
            self?.items[module]?.refresh()
        }
    }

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
        hiddenItems.onRenewHub = { [weak self] place in self?.renewHub(at: place) }
        hidden.placement = { [weak self] in self?.togglePlacement() }
        hidden.onChange = { [weak self] machine in self?.applyLayout(machine) }
        hiddenItems.onToggle = { [weak self] option in
            self?.model.closePanels()
            self?.openOrCollapse(option: option)
        }
        hiddenItems.onMenu = { [weak self] in self?.showToggleMenu() }
        MenuBarAllowanceReader.hubWindow = { [weak self] in self?.hub.button?.window }
    }

    func apply(_ settings: AppSettings) {
        // The items first: the machine's layout is then applied to the items that are there.
        hiddenItems.configure(settings.hiding)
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
        updateSeconds()
    }

    func refreshItems() {
        items.values.forEach { $0.refresh() }
    }

    /// The language changed: the items are drawn again, as their width can change too, and the tips rewritten.
    func relocalize() {
        items.values.forEach { $0.relocalize() }
        hiddenItems.refreshMark()
    }

    /// Only our visible status items on the island's display can constrain its right wing.
    func leftmostItemX(on screen: NSScreen) -> CGFloat? {
        // A wide separator is empty room, not an item in the way.
        let separators = [hiddenItems.separatorWindow, hiddenItems.alwaysHiddenWindow].map { window in
            window.flatMap { $0.frame.width < 60 ? $0 : nil }
        }
        let windows = [hub.button?.window, hiddenItems.toggleWindow] + separators + items.values.map(\.window)
        return windows.compactMap { window -> CGFloat? in
            guard let window, window.isVisible, window.screen == screen,
                  window.frame.minX >= screen.frame.midX, window.frame.width < screen.frame.width else { return nil }
            return window.frame.minX
        }.min()
    }

    func owns(_ window: NSWindow) -> Bool {
        window === hub.button?.window || hiddenItems.owns(window)
            || items.values.contains { $0.window === window }
    }

    /// Positions count from the right edge and macOS keeps its own items at about 170 and up, in the same
    /// units. Starting at the very right puts those items left of the toggle and separators, so hiding covers
    /// them without moving anything of theirs. The clock and Control Center stay to the right of everything.
    private static func makeHub(at position: CGFloat) -> NSStatusItem {
        let name = HiddenBarStatusItems.names.hub
        seedPosition(name, position)
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.autosaveName = name
        return item
    }

    /// The icon under a new name, when the order of the hiding items had to be put right.
    private func renewHub(at position: CGFloat) {
        NSStatusBar.system.removeStatusItem(hub)
        hub = Self.makeHub(at: position)
        configureHub()
    }

    /// Seeds macOS's saved position for a new item. ⌘-dragged items keep the place the user gave them.
    private static func seedPosition(_ name: String, _ position: CGFloat) {
        let key = "NSStatusItem Preferred Position \(name)"
        // A place below the lowest one macOS keeps in order (0 from an earlier version) is as good as none.
        if UserDefaults.standard.object(forKey: key) != nil,
           CGFloat(UserDefaults.standard.double(forKey: key)) >= HiddenBarOrder.lowest { return }
        UserDefaults.standard.set(Double(position), forKey: key)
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

    /// Shows the hidden items for `seconds` because something in them is worth a look.
    func peekHidden(seconds: Int) {
        hidden.peek(seconds: seconds)
    }

    /// After every reading of the monitor: the battery, the VPN and the calendar may call for a look.
    func checkPeeks() {
        watcher.check()
    }

    /// The number drawn on the toggle while items are hidden. Nil draws none.
    func showHiddenCount(_ count: Int?) {
        hiddenItems.setCount(count)
    }

    /// The shortcut. Option held, which the shortcut itself does not use, also opens the always-hidden section.
    func toggleHidden(option: Bool) {
        model.closePanels()
        openOrCollapse(option: option)
    }

    /// A click on the toggle, or the shortcut: shows the hidden items in the menu bar, or hides them again.
    private func openOrCollapse(option: Bool) {
        hiddenBar.close()
        hidden.toggle(option: option)
    }

    /// The shortcut, and the toggle's menu.
    func showSearch() {
        search.toggle()
    }

    /// Where the hiding separators are, in the same coordinates as other apps' menu bar items. Nil when not in use.
    private func searchGeometry() -> MenuBarSearchController.Geometry {
        func edge(_ window: NSWindow?) -> Double? {
            window.map { Double($0.frame.maxX) }
        }
        return .init(
            separatorMaxX: edge(hiddenItems.separatorWindow),
            alwaysHiddenMaxX: edge(hiddenItems.alwaysHiddenWindow)
        )
    }

    private func configureHub() {
        guard let button = hub.button else { return }
        button.image = NSImage(systemSymbolName: "square.grid.2x2", accessibilityDescription: "GlassWork")
        button.target = self
        button.action = #selector(hubClicked)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    @objc private func hubClicked() {
        if NSApp.currentEvent?.type == .rightMouseUp {
            showMenu()
        } else {
            model.toggleHub()
        }
    }

    /// The machine changed: the toggle and separators take the lengths and the mark it asks for.
    private func applyLayout(_ machine: HiddenBarMachine) {
        let layout = machine.layout
        guard layout != appliedLayout || machine.isCollapsed != isCollapsed else { return }
        appliedLayout = layout
        let collapsed = machine.isCollapsed && !isCollapsed
        isCollapsed = machine.isCollapsed
        hiddenItems.apply(layout, isCollapsed: machine.isCollapsed)
        if collapsed {
            // What is hidden may have changed while the items were shown.
            watcher.readSoon()
        }
    }

    private func togglePlacement() -> HiddenBarDriver.Placement? {
        guard let window = hiddenItems.toggleWindow, let screen = window.screen ?? NSScreen.main else { return nil }
        let barHeight = max(NSStatusBar.system.thickness, screen.frame.maxY - screen.visibleFrame.maxY)
        return HiddenBarDriver.Placement(
            separatorMaxX: window.frame.maxX,
            screenMaxY: screen.frame.maxY,
            barHeight: barHeight
        )
    }

    private func showToggleMenu() {
        guard let toggle = hiddenItems.toggle else { return }
        let menu = NSMenu()
        menu.addItem(withTitle: loc("Search menu bar items"), action: #selector(searchFromMenu), keyEquivalent: "")
            .target = self
        menu.addItem(withTitle: loc("Show hidden items"), action: #selector(openHiddenBar), keyEquivalent: "")
            .target = self
        toggle.menu = menu
        toggle.button?.performClick(nil)
        toggle.menu = nil
    }

    @objc private func searchFromMenu() {
        search.show()
    }

    @objc private func openHiddenBar() {
        model.closePanels()
        hiddenBar.open(option: false)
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
        menu.addItem(.separator())
        addHelpItems(to: menu)
        menu.addItem(.separator())
        menu.addItem(withTitle: loc("Quit GlassWork"), action: #selector(quit), keyEquivalent: "q").target = self
        hub.menu = menu
        hub.button?.performClick(nil)
        hub.menu = nil
    }

    private func addHelpItems(to menu: NSMenu) {
        let items: [(String, Selector)] = [
            (loc("How to Use GlassWork"), #selector(openGuide)),
            (loc("Show Welcome Again"), #selector(showWelcome)),
            (loc("Report a Problem…"), #selector(reportProblem)),
        ]
        for (title, action) in items {
            menu.addItem(withTitle: title, action: action, keyEquivalent: "").target = self
        }
    }

    @objc private func openGuide() {
        AppHelp.openGuide()
    }

    @objc private func showWelcome() {
        model.showWelcome()
    }

    @objc private func reportProblem() {
        AppHelp.reportProblem()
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

    /// What the Hidden Bar hangs from.
    var separatorWindowFrame: CGRect? {
        hiddenItems.toggleWindow?.frame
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
        func frame(_ window: NSWindow?) -> CGRect? {
            window.map { MenuBarSpace.flipped($0.frame) }
        }
        return HiddenGeometry(
            separator: frame(hiddenItems.separatorWindow),
            alwaysHidden: hidden.machine.isCollapsed ? nil : frame(hiddenItems.alwaysHiddenWindow),
            hub: frame(hub.button?.window)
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

extension StatusBarController {
    private func updateSeconds() {
        let data = model.monitor.everyday.data
        seconds.follow(SecondTickDemand.modules(shown: Set(items.keys), data: data, paused: secondsPaused))
        guard !watchingSeconds else { return }
        watchingSeconds = true
        withObservationTracking {
            _ = model.monitor.everyday.data
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.watchingSeconds = false
                self?.updateSeconds()
            }
        }
    }
}
