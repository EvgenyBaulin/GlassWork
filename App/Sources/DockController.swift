import AppKit
import GlassWorkCore
import GlassWorkUI
import SwiftUI

/// Borderless panels can take the keyboard while a folder or stack card is open.
private final class DockPanel: NSPanel {
    override var canBecomeKey: Bool {
        true
    }
}

/// Shows GlassWork's Dock and hides the system one while it runs.
///
/// Nothing here runs until the owner turns the Dock on in Settings.
@MainActor
final class DockController {
    unowned let model: AppModel
    let state = DockLiveState()
    private var cardSettingsWindow: NSWindow?
    var window: NSPanel?
    private var screens: NSObjectProtocol?
    private var workspace: [NSObjectProtocol] = []
    var tracker = DockLaunchTracker()
    var expiry: Task<Void, Never>?
    var bundleIDs: [String: String] = [:]
    var runningRefresh: Task<Void, Never>?
    /// Keeps the system Dock hidden if something else (⌥⌘D) turns its auto-hide off.
    private var autohideWatch: SystemDockAutohideWatch?
    /// What the view asked for.
    var requested = DockSpace.rest
    /// Files are being dragged out of the Dock: it stays revealed until they land.
    var isDraggingOut = false
    /// What the window is sized for.
    var space = DockSpace.rest
    var shrink: Task<Void, Never>?
    /// False while a Dock that hides itself is out of sight.
    var isRevealed = true
    /// The front app is in full screen on the Dock's screen: the Dock then hides as if auto-hide were on, and the
    /// pointer at the edge still brings it back, as the system Dock does.
    var isFullScreenFront = false
    lazy var fullScreen = DockFullScreenWatcher { [weak self] in self?.fullScreensChanged($0) }
    var coveredDisplays: Set<UInt32> = []
    var reveal = DockRevealState()
    var revealTiming = DockRevealTiming()
    var revealWakeup: Task<Void, Never>?
    var scheduledReveal: DockRevealState.Pending?
    let revealClock = ContinuousClock.now
    var revealGeneration = 0
    var revealAnimationDeadline: ContinuousClock.Instant?
    var revealAnimation = DockRevealTiming.Animation.slide

    lazy var pointerWatcher = DockPointerWatcher { [weak self] in self?.updateReveal() }
    private let tooltip = DockTooltip()
    private let newWindowProbe = DockNewWindowProbe()
    private lazy var scheduler = DockPresetScheduler { [weak self] in self?.applyScheduled($0) }
    private lazy var trash = DockTrash { [weak self] full in
        if self?.state.trashIsFull != full {
            self?.state.trashIsFull = full
        }
    }

    lazy var tiles = DockTileWatcher(state: state) { [weak self] in
        self?.window != nil && self?.isRevealed == true
    }

    lazy var minimized = DockMinimizedWatcher(state: state) { [weak self] in
        self?.place()
        self?.updateReveal()
    }

    private var cardDismissal: TransientDismissal?
    lazy var folders = DockFolders { [weak self] in self?.state.files = $0 }

    /// Long enough for icons to settle before the window closes in around them.
    private static let shrinkDelay = Duration.milliseconds(300)

    init(model: AppModel) {
        self.model = model
    }

    func apply(_ settings: DockSettings) {
        scheduler.follow(settings)
        model.shortcuts.setActive(.dockAutoHide, settings.isEnabled && !model.pauseReasons.isPaused)
        guard settings.isEnabled else {
            close()
            return
        }
        if window == nil {
            SystemDockGuard.install()
            SystemDockGuard.takeOver()
            isRevealed = !settings.autoHides
            reveal = DockRevealState(isRevealed: isRevealed)
            open()
        }
        if state.settings.position != settings.position {
            reveal = DockRevealState(isRevealed: isRevealed, displayID: reveal.displayID)
            cancelRevealWakeup()
        }
        state.settings = settings
        revealTiming = SystemDock.revealTiming
        folders.setPaused(model.pauseReasons.isPaused)
        folders.watch(settings.foldersToRead)
        refreshRunning()
        refreshRunningApps()
        place()
        updateReveal()
    }

    /// Runs on quit, and the saved values also restore after a crash on the next launch.
    func restoreSystemDock() {
        SystemDockGuard.restore()
    }

    private func open() {
        let panel = DockPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .dock
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        panel.becomesKeyOnlyIfNeeded = true
        // Hide Others in any app counts this app too now that it has a Dock icon.
        panel.canHide = false
        panel.contentView = nil
        installContent(in: panel)
        window = panel
        screens = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.fullScreen.refresh()
                self?.place()
                self?.updateReveal()
            }
        }
        observeApps()
        autohideWatch = SystemDockAutohideWatch()
    }

    private func installContent(in panel: NSPanel) {
        guard panel.contentView == nil else { return }
        let hosting = NSHostingView(
            rootView: DockView(state: state, monitor: model.monitor, actions: actions)
                .environment(\.panelActions, model.actions).appLocale().tracksWindowVisibility()
        )
        // The window's size is decided here. Left to the content it would grow from its corner, sideways.
        hosting.sizingOptions = []
        panel.contentView = hosting
    }

    private func observeApps() {
        let center = NSWorkspace.shared.notificationCenter
        let names = [
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.didHideApplicationNotification,
            NSWorkspace.didUnhideApplicationNotification,
            NSWorkspace.didActivateApplicationNotification,
        ]
        workspace = names.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                MainActor.assumeIsolated {
                    guard let controller = self, !controller.model.pauseReasons.isPaused else { return }
                    controller.noteUsed(app)
                    controller.refreshRunning()
                    controller.scheduleRunningRefresh()
                }
            }
        }
        NSWorkspace.shared.runningApplications.forEach(noteUsed)
        trash.start()
        if !model.pauseReasons.isPaused {
            fullScreen.start()
            tiles.start()
            minimized.start()
        }
    }

    /// Restores even with no window, so a Dock left hidden by a crash comes back once it is turned off.
    private func close() {
        if let window, model.hasCard(from: window) {
            model.closePanels()
        }
        shrink?.cancel()
        runningRefresh?.cancel()
        autohideWatch = nil
        trash.stop()
        tiles.stop()
        minimized.stop()
        tooltip.hide()
        fullScreen.stop()
        isFullScreenFront = false
        coveredDisplays = []
        pointerWatcher.stop()
        cancelRevealWakeup()
        reveal = DockRevealState()
        folders.watch([])
        state.openCard = nil
        state.page = 0
        updateCardDismissal(isOpen: false)
        isRevealed = true
        if let screens {
            NotificationCenter.default.removeObserver(screens)
        }
        screens = nil
        workspace.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        workspace = []
        expiry?.cancel()
        tracker = DockLaunchTracker()
        state.launching = []
        window?.close()
        window?.contentView = nil
        window = nil
        requested = .rest
        space = .rest
        if !SystemDockGuard.restore() {
            AppToast
                .show(loc("The system Dock could not be restored. Choose Restore System Dock in the Dock settings."))
        }
    }

    private func click(_ module: ModuleID) {
        let monitor = model.monitor
        var context = DockWidgetContext(
            timers: monitor.everyday.data.timers,
            devServers: monitor.developer.devServers,
            events: monitor.agenda.events,
            countsOnClick: CounterState(options: model.store.settings.module(.counter)?.options ?? [:]).countsOnClick
        )
        context.cardOptions = model.store.settings.dock.cardOptions(for: module)
        switch DockWidgetClick.resolve(module, context: context, at: Date()) {
        case .showCard: toggleCard(module)
        case let .perform(action): model.perform(action)
        case .toggleStopwatch: monitor.everyday.update { $0.stopwatch.toggle(at: Date()) }
        case .togglePlayback: monitor.nowPlaying.perform(.toggle)
        case .incrementCounter: model.store.update(undoable: false) { $0.updateCounter { $0.increment() } }
        case let .open(url): NSWorkspace.shared.open(url)
        }
    }

    private func toggleCard(_ module: ModuleID) {
        guard module.hasDockCard, let window, let screen else { return }
        let settings = state.settings
        let bar = frame(for: .rest, on: screen)
        let pointer = NSEvent.mouseLocation
        let visible = screen.visibleFrame
        let room = cardRoom(settings: settings, bar: bar, visible: visible)
        model.toggleCard(module, from: window, room: room) { size in
            DockBarLayout.cardFrame(
                size: size,
                pointer: pointer,
                bar: bar,
                settings: settings,
                visible: screen.visibleFrame
            )
        }
    }

    private var presets: [DockPreset] { DockPresets.offered(in: state.settings) }

    private func apply(_ preset: DockPreset) {
        let current = presets.first { $0.id == state.settings.activePreset }
        model.store.update { DockPresets.apply(preset, current: current, to: &$0.dock) }
    }

    /// Asks for a name in a dialog of the app's own, which needs no permission.
    private func savePreset() {
        let alert = NSAlert()
        alert.messageText = loc("Save Current as Preset")
        alert.addButton(withTitle: loc("Save"))
        alert.addButton(withTitle: loc("Cancel"))
        let field = NSTextField(frame: CGRect(x: 0, y: 0, width: 240, height: 24))
        field.placeholderString = loc("Preset name")
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn, !field.stringValue.isEmpty else { return }
        let name = field.stringValue
        model.store.update { settings in
            let preset = DockPresets.capture(settings.dock, id: UUID().uuidString, name: name)
            DockPresets.store(preset, in: &settings.dock)
            settings.dock.activePreset = preset.id
        }
    }

    private func turnPage(by count: Int) {
        state.page = max(state.arrangement.page + count, 0)
        place()
    }

    /// A card closes on Esc, on a click anywhere else, and when another app comes forward.
    private func updateCardDismissal(isOpen: Bool) {
        guard isOpen != (cardDismissal != nil) else { return }
        cardDismissal?.stop()
        cardDismissal = nil
        guard isOpen, let window else {
            DispatchQueue.main.async { [weak self] in
                if let self, !isRevealed, state.openCard == nil { window?.contentView = nil }
            }
            return
        }
        window.makeKey()
        let dismissal = TransientDismissal(panel: window) { [weak self] in self?.state.openCard = nil }
        dismissal.start()
        cardDismissal = dismissal
    }

    func runningApp(_ app: DockApp) -> NSRunningApplication? {
        let apps = NSWorkspace.shared.runningApplications
        return apps.first { running in
            let bundleID = bundleIDs[app.path]
            return (bundleID != nil && running.bundleIdentifier == bundleID)
                || running.bundleURL?.path(percentEncoded: false) == app.path
        }
    }

    /// Remembers an app that started or quit, for the recents section.
    private func noteUsed(_ running: NSRunningApplication?) {
        if let app = running?.dockApp {
            state.recentApps = DockRecents.record(app, in: state.recentApps)
        }
    }

    private func target(of running: NSRunningApplication) -> QuitTarget {
        QuitTarget(
            pid: running.processIdentifier,
            name: running.localizedName ?? "",
            bundleID: running.bundleIdentifier,
            path: running.bundleURL?.path(percentEncoded: false)
        )
    }

    private func commands(for app: DockApp) -> [DockAppCommand] {
        let running = runningApp(app)
        let canQuit = running.map { !QuitPolicy.isProtected(target(of: $0)) } ?? false
        return DockAppCommand.offered(isRunning: running != nil, canQuit: canQuit)
    }

    private func perform(_ command: DockAppCommand, on app: DockApp) {
        let running = runningApp(app)
        switch command {
        case .open: launch(app)
        case .showInFinder: NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: app.path)])
        case .showAllWindows: running.map(AppExpose.show)
        case .hide: running?.hide()
        case .hideOthers: hideOthers(than: running)
        case .quit, .forceQuit:
            if let running {
                model.quit(target(of: running), force: command == .forceQuit)
            }
        }
    }

    private func windows(of app: DockApp) -> [DockWindowItem] {
        runningApp(app).map { DockAppWindows.list(pid: $0.processIdentifier) } ?? []
    }

    func hideOthers(than kept: NSRunningApplication?) {
        kept?.activate()
        let own = NSRunningApplication.current
        let others = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0 != kept && $0 != own
        }
        others.forEach { $0.hide() }
    }

    /// Grows at once, so nothing is cut off. Shrinks late, so nothing is cut off on the way down either.
    func updateSpace() {
        shrink?.cancel()
        // A bouncing icon rises above the bar, wherever the pointer has gone.
        let wanted = max(requested, state.launching.isEmpty ? .rest : .magnified)
        updateReveal()
        if wanted >= space {
            space = wanted
            place()
        } else {
            shrink = Task { [weak self] in
                try? await Task.sleep(for: Self.shrinkDelay)
                guard let self, !Task.isCancelled else { return }
                space = wanted
                place()
            }
        }
    }

    /// An edge reveal chooses the display; keyboard focus alone never moves the Dock.
    var screen: NSScreen? {
        NSScreen.screens.first { $0.dockDisplayID == reveal.displayID } ?? NSScreen.screens.first
    }

    func frame(for space: DockSpace, on screen: NSScreen, isRevealed: Bool = true) -> CGRect {
        let settings = state.fittedSettings
        let count = state.arrangement.slots.count
        let topInset = screen.frame.maxY - screen.visibleFrame.maxY
        // The window never outgrows the screen, whatever the icon size or the card open above the bar.
        let limit = CGSize(
            width: screen.frame.width,
            height: screen.frame.height - topInset - DockBarLayout.screenGap
        )
        return DockBarLayout.windowFrame(
            size: DockBarLayout.windowSize(for: space, count: count, settings: settings, limit: limit),
            position: settings.position,
            screen: screen.frame,
            topInset: topInset,
            isRevealed: isRevealed
        )
    }

    /// A hidden Dock leaves the screen list as well: the frame alone could land on a neighbouring display.
    func place(sliding: Bool = false) {
        guard let window, let screen else { return }
        // Full-screen membership is granted only for an explicit edge reveal, never for a hidden Dock.
        window.collectionBehavior = isFullScreenFront
            ? (isRevealed ? [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
                : [.stationary, .ignoresCycle])
            : [.canJoinAllSpaces, .stationary, .ignoresCycle]
        measureRoom(on: screen)
        let target = frame(for: space, on: screen, isRevealed: isRevealed)
        if isRevealed {
            installContent(in: window)
            window.orderFront(nil)
        }
        animateReveal(in: window, to: target, sliding: sliding)
    }

    /// A side Dock has only what is left below the menu bar.
    private func measureRoom(on screen: NSScreen) {
        let length = state.settings.position.isVertical ? screen.visibleFrame.height : screen.frame.width
        // Icons magnified near the pointer push the ends of the bar out; that room must stay on the screen too.
        let overhang = state.settings.magnifies
            ? 2 * ceil(DockMagnification.reach) * DockBarLayout.growth(state.settings)
            : 0
        let room = max(length - 2 * DockBarLayout.screenGap - overhang, 0)
        if state.available != room {
            state.available = room
        }
    }

    func leaveScreenIfHidden() {
        if !isRevealed {
            tooltip.hide()
            window?.orderOut(nil)
            // A fade leaves the window in place. Prepare the off-screen origin for a later slide as well.
            if let screen {
                window?.setFrame(frame(for: space, on: screen, isRevealed: false), display: false)
            }
            // Only after the slide finishes. Persistent choices live in `state`, outside the view tree.
            if state.openCard == nil {
                window?.contentView = nil
            }
        }
    }
}

extension DockController {
    /// The Dock stays while a card it opened is up, and goes once it closes.
    func cardsChanged() {
        updateReveal()
    }

    func customizeCard(_ module: ModuleID) {
        model.closePanels()
        let window = cardSettingsWindow ?? NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 720, height: 640),
            styleMask: [.titled, .closable], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.title = module.title
        window.contentView = NSHostingView(rootView: DockCardSettings(
            module: module, store: model.store, monitor: model.monitor,
            close: { [weak window] in window?.close() }
        ).environment(\.panelActions, model.actions).appLocale())
        if cardSettingsWindow == nil { window.center() }
        cardSettingsWindow = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private var actions: DockActions {
        var actions = DockActions(
            open: { [weak self] app in
                self?.model.closePanels()
                self?.launch(app)
            },
            clickWidget: { [weak self] in self?.click($0) },
            holdWidget: { [weak self] in self?.toggleCard($0) },
            update: { [weak self] change in
                self?.model.store.update { $0.dock.items = change($0.dock.items) }
            },
            needsSpace: { [weak self] space in
                self?.requested = space
                if space == .folder {
                    self?.tooltip.hide()
                }
                self?.updateCardDismissal(isOpen: space == .folder)
                self?.updateSpace()
            },
            commands: { [weak self] in self?.commands(for: $0) ?? [] },
            perform: { [weak self] in self?.perform($0, on: $1) },
            turnPage: { [weak self] in self?.turnPage(by: $0) },
            openFile: { NSWorkspace.shared.open(URL(filePath: $0)) },
            showFolder: { NSWorkspace.shared.open(URL(filePath: $0, directoryHint: .isDirectory)) },
            change: { [weak self] change in self?.model.store.update { change(&$0.dock) } },
            presets: { [weak self] in self?.presets ?? [] },
            applyPreset: { [weak self] in self?.apply($0) },
            savePreset: { [weak self] in self?.savePreset() },
            openSettings: { [weak self] in self?.model.showMainWindow(.dock) }
        )
        actions.customizeWidget = { [weak self] in self?.customizeCard($0) }
        actions.click = { [weak self] app, modifiers in self?.click(app, modifiers: modifiers) }
        actions.trash = trash.actions
        actions.restoreWindow = { [weak self] in self?.minimized.restore($0) }
        actions.closeWindow = { [weak self] in self?.minimized.close($0) }
        addFileActions(to: &actions)
        actions.cancelDownload = { [weak self] in self?.folders.cancel($0) }
        actions.windows = { [weak self] in self?.windows(of: $0) ?? [] }
        actions.raiseWindow = { [weak self] app, window in
            if let running = self?.runningApp(app) {
                running.activate()
                let pid = running.processIdentifier
                Task { await WindowAccessibility.shared.raise(window, pid: pid) }
            }
        }
        actions.canOpenNewWindow = { [weak self] in
            self?.runningApp($0).map { self?.newWindowProbe.canOpen(pid: $0.processIdentifier) ?? false } ?? false
        }
        actions.newWindow = { [weak self] app in
            if let running = self?.runningApp(app) {
                running.activate()
                let pid = running.processIdentifier
                Task { await WindowAccessibility.shared.newWindow(pid: pid) }
            }
        }
        actions.turnOffPreset = { [weak self] in self?.turnOffPreset() }
        actions.hover = { [weak self] hover in
            guard let self else { return }
            if state.openCard != nil {
                tooltip.hide()
            } else {
                tooltip.update(hover, in: window, position: state.settings.position)
            }
        }
        return actions
    }
}

/// Presets by hand and on a schedule.
extension DockController {
    private func turnOffPreset() {
        let active = presets.first { $0.id == state.settings.activePreset }
        model.store.update { DockPresets.turnOff(current: active, in: &$0.dock) }
    }

    private func applyScheduled(_ rule: DockPresetRule) {
        guard state.settings.activePreset != rule.presetID else { return }
        guard let id = rule.presetID else { return turnOffPreset() }
        if let preset = presets.first(where: { $0.id == id }) { apply(preset) }
    }
}
