import AppKit
import GlassWorkCore
import GlassWorkUI
import SwiftUI

/// The Hidden Bar: a second bar under the menu bar with everything hidden left of ‹.
///
/// The menu bar itself stays collapsed. Pressing or moving an item opens it for as long as that takes: the item
/// has to be on screen for its menu to open where it is, and for a ⌘-drag to reach it. Reading where items are
/// while collapsed on macOS 27 needs the same, so a full reading is kept and reused while the set of items holds.
@MainActor
final class HiddenBarController {
    let model: HiddenBarModel
    private unowned let app: AppModel
    private unowned let bar: StatusBarController
    private var panel: GlassPanel?
    private var dismissal: TransientDismissal?
    /// Where the open bar hangs from: it grows and shrinks to the left and down.
    private var topRight = CGPoint.zero
    /// Counts openings and closings, so a closed bar stops following what it shows.
    private var generation = 0
    private var reading: Task<Void, Never>?
    private var work: Task<Void, Never>?
    /// The last reading taken with every item on screen.
    private var fullReading: [HiddenBarItem] = []

    /// The menu bar needs a moment to lay out again after a separator changes length.
    private static let settle = Duration.milliseconds(350)
    private static let gap: CGFloat = 6
    /// The divider, search and settings buttons right of the items, and the bar's padding.
    private static let controlsWidth: CGFloat = 90
    private static let ownPID = ProcessInfo.processInfo.processIdentifier

    init(app: AppModel, bar: StatusBarController) {
        self.app = app
        self.bar = bar
        model = HiddenBarModel(icon: { item in
            item.owner == .glassWork
                ? NSApp.applicationIconImage
                : NSRunningApplication(processIdentifier: item.entry.pid)?.icon
        })
        model.actions = makeActions()
    }

    var isOpen: Bool {
        panel != nil
    }

    func apply(_ hiding: HidingSettings) {
        let hasAlwaysHidden = hiding.isEnabled && hiding.hasAlwaysHidden
        if hasAlwaysHidden != model.hasAlwaysHidden {
            // The sections read before no longer hold.
            fullReading = []
        }
        model.hasAlwaysHidden = hasAlwaysHidden
        if !hiding.isEnabled {
            close()
        }
    }

    func toggle(option: Bool) {
        if isOpen {
            close()
        } else {
            open(option: option)
        }
    }

    func open(option: Bool) {
        close()
        app.closePanels()
        app.closeQuickPaste()
        app.closeQuickQuit()
        model.showsAlwaysHidden = option && model.hasAlwaysHidden
        model.message = nil
        model.maxRowWidth = nil
        // Measured at the size it wants: without this the hosting view reports the smallest it can squeeze into.
        let view = HiddenBarView(model: model)
            .fixedSize()
            .glassEffect(.regular, in: .rect(cornerRadius: HiddenBarView.cornerRadius))
            .appLocale()
        let hosting = NSHostingView(rootView: view)
        // The bar sizes its window itself, after each change has landed. Left to the hosting view, the window is
        // resized in the middle of its own layout, which moves the view, which asks for another layout, until
        // AppKit gives up with an exception and the app quits.
        hosting.sizingOptions = []
        // Hung just under the menu bar, the window would get the notch's safe area. The bar has nothing to keep
        // clear of, so it takes none.
        hosting.safeAreaRegions = []
        let window = GlassPanel()
        window.contentView = hosting
        let place = frame(for: hosting.fittingSize)
        window.setFrame(place, display: false)
        window.makeKeyAndOrderFront(nil)
        panel = window
        topRight = CGPoint(x: place.maxX, y: place.maxY)
        generation += 1
        followContent(generation)
        let dismissal = TransientDismissal(panel: window, isStatusItem: { [weak app] in
            app?.isStatusItem($0) ?? false
        }) { [weak self] in self?.close() }
        dismissal.start()
        self.dismissal = dismissal
        refresh()
    }

    func close() {
        guard let panel else { return }
        dismissal?.stop()
        dismissal = nil
        generation += 1
        panel.close()
        self.panel = nil
    }

    /// Reads the menu bar again, for the bar and the Settings lists.
    func refresh() {
        model.hasAccessibility = Accessibility.isTrusted
        model.hasScreenRecording = MenuBarPictures.isAllowed
        guard model.hasAccessibility else {
            model.items = []
            return
        }
        guard reading == nil, work == nil else { return }
        model.isLoading = true
        reading = Task { [weak self] in
            await self?.read()
            self?.model.isLoading = false
            self?.reading = nil
        }
    }

    // MARK: Reading

    private func read() async {
        let items = await currentItems()
        guard bar.isHiddenCollapsed else {
            fullReading = items
            await takePictures(items)
            model.items = items
            return
        }
        if let reused = HiddenBarItems.reuse(fullReading, for: items), !needsPictures(reused) {
            model.items = reused
            return
        }
        model.items = await survey()
    }

    private func needsPictures(_ items: [HiddenBarItem]) -> Bool {
        model.hasScreenRecording && !HiddenBarItems.missingPictures(items, kept: Set(model.pictures.keys)).isEmpty
    }

    /// Opens the menu bar for a moment, reads where everything is and pictures what is hidden, then closes it.
    private func survey() async -> [HiddenBarItem] {
        bar.expandHidden(all: true)
        // The usual timer would collapse the bar half way when it is set short.
        bar.holdHiddenOpen(true)
        let items = await settledItems()
        await takePictures(items)
        bar.collapseHidden()
        fullReading = items
        return items
    }

    /// Read once the menu bar has laid out again, and again while it is still placing items.
    private func settledItems() async -> [HiddenBarItem] {
        var items: [HiddenBarItem] = []
        for _ in 0 ..< 6 {
            try? await Task.sleep(for: Self.settle)
            items = await currentItems()
            if !HiddenBarItems.needsSurvey(items) {
                break
            }
        }
        return items
    }

    /// Every item where it is now, without opening the menu bar.
    func currentItems() async -> [HiddenBarItem] {
        let entries = await MenuBarInventory.read(MenuBarInventory.runningApps()) + bar.ownEntries()
        let place = bar.hiddenGeometry()
        return HiddenBarItems.items(
            entries,
            separatorMaxX: place.separator.map { Double($0.maxX) },
            alwaysHiddenMaxX: place.alwaysHidden.map { Double($0.maxX) },
            ownPID: Self.ownPID
        )
    }

    /// Pictures are kept until the set of items changes; those of items that left are dropped.
    private func takePictures(_ items: [HiddenBarItem]) async {
        let keys = Set(items.map(\.pictureKey))
        model.pictures = model.pictures.filter { keys.contains($0.key) }
        guard model.hasScreenRecording else { return }
        let missing = HiddenBarItems.missingPictures(items, kept: Set(model.pictures.keys))
        let taken = await MenuBarPictures.take(missing)
        model.pictures.merge(taken) { _, new in new }
    }

    /// The item once the menu bar shows it, with its place now.
    private func placed(_ item: HiddenBarItem) async -> HiddenBarItem? {
        for _ in 0 ..< 8 {
            try? await Task.sleep(for: .milliseconds(150))
            let found = await currentItems().first { $0.isSameItem(as: item) }
            if let found, found.entry.isOnScreen, isOnAScreen(found.entry.frame) {
                return found
            }
        }
        return nil
    }

    private func isOnAScreen(_ frame: CGRect) -> Bool {
        NSScreen.screens.contains { MenuBarSpace.flipped($0.frame).contains(CGPoint(x: frame.midX, y: frame.midY)) }
    }

    // MARK: Pressing

    /// Opens the item's own menu where the item is, and hides everything again once that menu closes.
    private func press(_ item: HiddenBarItem) {
        guard work == nil else { return }
        close()
        work = Task { [weak self] in
            await self?.reading?.value
            await self?.performPress(item)
            self?.work = nil
        }
    }

    private func performPress(_ item: HiddenBarItem) async {
        bar.expandHidden(all: item.section == .alwaysHidden)
        bar.holdHiddenOpen(true)
        try? await Task.sleep(for: Self.settle)
        guard let placed = await placed(item) else {
            bar.collapseHidden()
            return
        }
        if placed.owner == .glassWork {
            _ = bar.pressOwn(placed.entry.identifier)
        } else {
            let entry = placed.entry
            let pressed = await Task.detached { MenuBarInventory.press(entry) }.value
            if !pressed {
                await MenuBarMover.click(at: HiddenBarMove.grip(entry.frame))
            }
        }
        await waitForMenu(of: placed.entry.pid)
    }

    /// Collapses once the menu has opened and closed. When no menu shows, the usual timer hides the bar later.
    private func waitForMenu(of pid: Int32) async {
        var sawMenu = false
        var attempt = 0
        // However long the menu stays open, the bar stays open under it.
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(300))
            attempt += 1
            if MenuWindows.isOpen(pid: pid, own: pid == Self.ownPID) {
                sawMenu = true
            } else if sawMenu {
                bar.collapseHidden()
                return
            } else if attempt >= 9 {
                break
            }
        }
        bar.holdHiddenOpen(false)
    }

    // MARK: Moving

    private func move(_ item: HiddenBarItem, to target: MenuBarSection) {
        guard work == nil, item.isMovable, item.section != target, model.hasAccessibility else { return }
        model.busyItem = item.id
        model.message = nil
        // The posted drag would count as a click outside the bar.
        dismissal?.stop()
        work = Task { [weak self] in
            guard let self else { return }
            // A reading under way opens and closes the menu bar too: let it finish first.
            await reading?.value
            let landed = await performMove(item, to: target)
            model.busyItem = nil
            model.isLoading = false
            if !landed {
                model.message = loc("""
                \(item.name) did not move. Hold ⌘ and drag it across ‹ in the menu bar instead.
                """)
            }
            dismissal?.start()
            work = nil
        }
    }

    private func performMove(_ item: HiddenBarItem, to target: MenuBarSection) async -> Bool {
        bar.expandHidden(all: true)
        bar.holdHiddenOpen(true)
        try? await Task.sleep(for: Self.settle)
        guard let placed = await placed(item) else {
            bar.collapseHidden()
            return false
        }
        let place = bar.hiddenGeometry()
        guard let separator = place.separator,
              let drop = HiddenBarMove.dropPoint(to: target, separator: separator, alwaysHidden: place.alwaysHidden)
        else {
            bar.collapseHidden()
            return false
        }
        await MenuBarMover.commandDrag(from: HiddenBarMove.grip(placed.entry.frame), to: drop)
        let items = await settledItems()
        await takePictures(items)
        bar.collapseHidden()
        fullReading = items
        model.items = items
        return HiddenBarMove.didLand(item, in: target, now: items)
    }

    /// Drags the separator right next to the GlassWork icon, so everything left of it is hidden.
    private func hideEverything() {
        guard work == nil, model.hasAccessibility else { return }
        model.message = nil
        model.isLoading = true
        work = Task { [weak self] in
            guard let self else { return }
            await reading?.value
            bar.expandHidden(all: true)
            bar.holdHiddenOpen(true)
            try? await Task.sleep(for: Self.settle * 2)
            let place = bar.hiddenGeometry()
            if let separator = place.separator, let hub = place.hub {
                await MenuBarMover.commandDrag(
                    from: HiddenBarMove.separatorGrip(separator),
                    to: HiddenBarMove.besideHub(hub)
                )
            }
            let items = await settledItems()
            await takePictures(items)
            bar.collapseHidden()
            fullReading = items
            model.items = items
            model.isLoading = false
            if !HiddenBarItems.isEverythingHidden(items) {
                model.message = loc("Some items are still shown. Hold ⌘ and drag ‹ next to the GlassWork icon.")
            }
            work = nil
        }
    }

    // MARK: Window

    /// Under the menu bar, its right edge under the separator's.
    private func frame(for size: CGSize) -> CGRect {
        let anchor = bar.separatorWindowFrame
        let screen = NSScreen.screens.first { $0.frame.contains(CGPoint(x: anchor?.midX ?? 0, y: anchor?.midY ?? 0)) }
            ?? NSScreen.main
        guard let screen else { return CGRect(origin: .zero, size: size) }
        let barHeight = max(NSStatusBar.system.thickness, screen.frame.maxY - screen.visibleFrame.maxY)
        let top = screen.frame.maxY - barHeight - Self.gap
        let right = anchor?.maxX ?? screen.visibleFrame.maxX
        let minX = screen.visibleFrame.minX + 8
        let maxX = screen.visibleFrame.maxX - size.width - 8
        let x = min(max(right - size.width, minX), max(minX, maxX))
        return CGRect(x: x, y: top - size.height, width: size.width, height: size.height)
    }

    /// The bar grows and shrinks as items are read: each change resizes it once it has landed.
    private func followContent(_ opened: Int) {
        withObservationTracking {
            _ = (model.items, model.pictures, model.message, model.hasAccessibility, model.hasAlwaysHidden)
            _ = (model.showsAlwaysHidden, model.maxRowWidth, model.busyItem)
        } onChange: { [weak self] in
            // Told before the change is made: size the bar on the next turn, when the view shows it.
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.generation == opened else { return }
                    self.fitToContent()
                    self.followContent(opened)
                }
            }
        }
    }

    /// Sized to what the bar shows, still hung from its top right corner. Too many items for the screen: the rows
    /// scroll sideways instead of running off it.
    private func fitToContent() {
        guard let panel, let hosting = panel.contentView else { return }
        let size = hosting.fittingSize
        if model.maxRowWidth == nil, let screen = panel.screen ?? NSScreen.main {
            let room = screen.visibleFrame.width - 16
            if size.width > room {
                // The change sizes the bar again.
                model.maxRowWidth = room - Self.controlsWidth
                return
            }
        }
        guard size != panel.frame.size else { return }
        let x = max(topRight.x - size.width, 8)
        panel.setFrame(CGRect(x: x, y: topRight.y - size.height, width: size.width, height: size.height), display: true)
    }

    private func makeActions() -> HiddenBarActions {
        var actions = HiddenBarActions()
        actions.press = { [weak self] in self?.press($0) }
        actions.move = { [weak self] in self?.move($0, to: $1) }
        actions.openSearch = { [weak self] in
            self?.close()
            self?.bar.showSearch()
        }
        actions.openSettings = { [weak self] in
            self?.close()
            self?.model.wantsSettings = true
            self?.app.showMainWindow(.menuBar)
        }
        actions.openMenuBarSettings = { PermissionReader.openSettings(.menuBar) }
        actions.openPermission = { [weak self] permission in
            self?.close()
            // Through the same steps as the Permissions page: a switch left on for an earlier build is cleared,
            // or macOS would show it on and never ask.
            Task { await PermissionAsker.fix(permission, isNotAsked: false) }
        }
        actions.hideEverything = { [weak self] in self?.hideEverything() }
        actions.showBar = { [weak self] in self?.open(option: false) }
        actions.refresh = { [weak self] in self?.refresh() }
        actions.turnOnAlwaysHidden = { [weak self] in
            self?.app.store.update { $0.hiding.hasAlwaysHidden = true }
        }
        return actions
    }
}

/// Whether an app shows a menu or a popover: a window of its own above the menu bar's level.
@MainActor
enum MenuWindows {
    private static let statusLevel = Int(CGWindowLevelForKey(.statusWindow))

    static func isOpen(pid: Int32, own: Bool) -> Bool {
        if own, NSApp.windows.contains(where: { $0.isVisible && $0 is GlassPanel }) {
            return true
        }
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        return list.contains { info in
            (info[kCGWindowOwnerPID as String] as? Int32) == pid
                && (info[kCGWindowLayer as String] as? Int ?? 0) > statusLevel
        }
    }
}
