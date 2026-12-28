import AppKit
import GlassWorkCore
import GlassWorkUI
import Observation
import SwiftUI
import UserNotifications
import WidgetKit

/// Owns the app's long-lived objects and keeps them in step with settings.
@MainActor
final class AppModel {
    let updates: UpdateController
    private(set) lazy var softwareUpdates = SoftwareUpdatesController(model: monitor.softwareUpdates, store: store)
    let store = SettingsStore()
    let sessionStore = SessionStore()
    let sessionBootTime = SessionStore.bootTime()
    let sessionUndo = SessionUndoController()
    let island = IslandStore()
    let buildWatcher = BuildWatcher()
    let focusWatcher = FocusWatcher()
    private lazy var islandController = IslandController(
        store: island, actions: islandActions, windowTiles: windowTiles,
        statusItemsMinX: { [weak self] in self?.statusBar.leftmostItemX(on: $0) },
        shelfItemCount: { [weak self] in self?.monitor.shelf.items.count ?? 0 },
        dropOnShelf: { [weak self] urls in
            Task { @MainActor in
                await self?.monitor.shelf.add(urls)
                self?.updateIsland()
            }
        }
    )
    private(set) lazy var islandFeeds = IslandFeeds { [weak self] in self?.updateIsland() }
    lazy var islandFullScreen = IslandFullScreen { [weak self] in self?.updateIsland() }
    private let diagnostics = DiagnosticsReporter()
    private lazy var endpointConnectivity = EndpointConnectivity { [weak self] available in
        self?.endpointsConnectionChanged(available)
    }

    let monitor = SystemMonitor(
        nowPlaying: NowPlayingBridge.makeStore(),
        personal: PersonalWidgetStore(library: SystemPhotoLibrary(), contacts: SystemBirthdays())
    )
    private(set) lazy var updatePause = UpdatePauseController(monitor: monitor)
    private let fanSensors = FanSensorSource()
    private(set) lazy var fans = makeFans()
    private(set) lazy var charging = makeCharging()
    lazy var panels = PanelController(model: self)
    lazy var statusBar = StatusBarController(model: self)
    private lazy var settingsWindow = SettingsWindowController(model: self)
    lazy var mainWindow = MainWindowController(model: self)
    /// The settings page chosen under Menu Bar or Settings in the main window.
    let settingsNavigation = SettingsNavigation()
    /// Whether the old SafeNet filter is still on, for the Network Protection page.
    let legacyFilter = LegacyFilterDetector()
    private lazy var runningApps = RunningAppsObserver(store: monitor.apps)
    private lazy var quickQuit = QuickQuitController(model: self)
    private let quitter = QuitService(system: WorkspaceQuitSystem())
    lazy var dock = DockController(model: self)
    private(set) lazy var clipboard = ClipboardController(model: self)
    private lazy var textCapture = TextCaptureController(model: self)
    private(set) lazy var windowTiles = WindowTilesController(model: self)
    private lazy var location = LocationProvider(store: monitor.weather)
    private lazy var nowPlaying = NowPlayingBridge(
        store: monitor.nowPlaying,
        // The Now Playing widget follows the song, so a long refresh interval for the other widgets does not apply.
        refreshSeconds: min(store.settings.widgets.refreshSeconds, 60)
    )
    let shortcuts = ShortcutCenter()
    private var openPanel = PanelDemand.none
    private var snapshotGate = SnapshotWriteGate()
    private var isSettingsOpen = false
    private var visibleSection: MainSection?
    private var isQuickQuitOpen = false
    var timer: Timer?
    /// What keeps background reading stopped right now; see `PauseReasons`.
    var pauseReasons = PauseReasons()
    /// The repository picked in the XL Git widget, written to the snapshot.
    var widgetGitSelection: String?
    var heartbeatSeconds = 0
    var thresholds = ThresholdTracker()
    var usageAlerts = AIUsageAlertTracker()
    var pingOutages = PingOutageTracker()
    var wasTrafficPaused = false
    var wasFilterOff = false
    /// Widgets in the system's desktop layer, as WidgetKit last reported them.
    private var systemWidgetKinds: Set<WidgetKind> = []
    var widgetBatteryUsesAccessories = false

    init(updates: UpdateController) {
        self.updates = updates
        observeSleep()
        observeFrontApp()
        // First, so nothing takes the default keys of a shortcut the user changed.
        shortcuts.apply(store.settings.shortcuts)
        shortcuts.onRefused = { [diagnostics] in diagnostics.record(.shortcutRefused(action: $0.id)) }
        monitor.activity.onGitHubFailed = { [diagnostics] in diagnostics.record(.gitHubFailed(status: $0)) }
        shortcuts.bind(.hub) { [weak self] in self?.toggleHub() }
        shortcuts.setActive(.hub, true)
        bindFansAndModules()
        _ = textCapture
        Task { await monitor.clipboard.load() }
        Task { await monitor.shelf.load() }
        Task { await monitor.apps.load() }
        monitor.keepNetworkDay(in: NetworkDayLog())
        _ = runningApps
        _ = quickQuit
        SystemDockGuard.recoverAtLaunch(dockIsOn: store.settings.dock.isEnabled)
        monitor.activity.setEndpointNetworkAvailable(false)
        _ = endpointConnectivity
        applySettings()
        monitor.developer.restore(aiUsage: SnapshotStore().read(WidgetSnapshot.self, for: WidgetSnapshot.key)?.aiUsage)
        checkSystemWidgets()
        fans.onFailsafe = { celsius in
            FanNotifications.failsafe(
                celsius: celsius,
                title: loc("CPU \(Format.temperature(celsius)) — switched to Max"),
                body: loc("Average CPU went above 95 °C. Max stays on until you pick a mode.")
            )
        }
        restoreSession()
        charging.start()
        buildWatcher.onChange = { [weak self] in self?.updateIsland() }
        monitor.onUpdate = { [weak self] in
            self?.statusBar.refreshItems()
            self?.statusBar.checkPeeks()
            self?.checkAlerts()
            self?.checkUsageAndPing()
            self?.checkTrafficPause()
            self?.updateIsland()
            self?.rememberDevices()
        }
        monitor.start()
        monitor.netGuard?.start()
        observeWidgetCommands()
        writeHeartbeat()
        scheduleHeartbeat()
        showFirstRunWindow()
    }

    /// Gives the system Dock back when the app quits.
    func prepareToQuit() {
        saveSession()
        sessionUndo.close()
        endpointConnectivity.stop()
        monitor.netGuard?.prepareToQuit()
        islandController.stop()
        islandFeeds.stop()
        focusWatcher.stop()
        charging.prepareToQuit()
        softwareUpdates.stop()
        dock.restoreSystemDock()
        monitor.apps.saveNow()
        monitor.nowPlaying.stop()
        nowPlaying.prepareToQuit()
        panels.flushDetached()
    }

    func showMainWindow() {
        panels.closeTransient()
        mainWindow.show()
    }

    func showMainWindow(_ section: MainSection) {
        panels.closeTransient()
        mainWindow.show(section)
    }

    /// The welcome comes first on a new Mac.
    func showMainWindowAtLaunch() {
        if store.settings.welcomeCompleted {
            showMainWindow()
        }
    }

    func showFanCurves() {
        panels.closeTransient()
        settingsNavigation.selection = .fans
        settingsNavigation.fanCurveRequests += 1
        mainWindow.show(.settings)
    }

    func togglePanel(_ module: ModuleID, from button: NSStatusBarButton) {
        panels.toggle(module, from: button)
    }

    /// Stopwatch and Appearance act on the click itself, Keep Awake on an Option-click.
    func performClickAction(_ module: ModuleID) {
        panels.closeTransient()
        let store = monitor.everyday
        switch module {
        case .keepAwake: store.toggleKeepAwake()
        case .stopwatch: store.update { $0.stopwatch.toggle(at: Date()) }
        case .appearance: Appearance.toggle()
        default: break
        }
    }

    /// A click on the Colours item: the eyedropper, then the item says "Copied" for a moment.
    /// Press and hold on the Stopwatch item.
    func resetStopwatch() {
        panels.closeTransient()
        monitor.everyday.update { $0.stopwatch.reset() }
    }

    func showPanel(_ module: ModuleID, beside frame: CGRect) {
        panels.show(module, beside: frame)
    }

    func toggleHub() {
        panels.toggleHub(from: statusBar.hubButton)
    }

    func panelsChanged(_ demand: PanelDemand) {
        openPanel = demand
        updateDemand()
        dock.cardsChanged()
        // Demand is set first, so the panel's first reading is the one this asks for.
        if demand.isOpen {
            monitor.refresh()
            monitor.apps.refresh()
        }
    }

    /// What the main window has on screen, or nil while it is closed or covered.
    func mainWindowChanged(visibleSection: MainSection?) {
        guard self.visibleSection != visibleSection else { return }
        self.visibleSection = visibleSection
        // The fan and sensor settings show live readings, which no panel may be asking for.
        isSettingsOpen = visibleSection?.hasSettingsPages == true
        updateDemand()
        if visibleSection == .apps || visibleSection == .overview {
            monitor.refresh(includingSlow: true)
            monitor.apps.refresh()
        } else if isSettingsOpen {
            monitor.refresh()
        }
    }

    func quickQuitChanged(isOpen: Bool) {
        isQuickQuitOpen = isOpen
        updateDemand()
        if isOpen {
            monitor.apps.refresh()
        }
    }

    /// Every Quit in the app comes through here. The service decides what may be quit, not the buttons.
    func quit(_ target: QuitTarget, force: Bool) {
        if quitter.quit(target, force: force) == .sent {
            monitor.refresh()
        }
    }

    /// Runs now and again whenever settings change.
    private func applySettings() {
        withObservationTracking {
            _ = store.settings
            _ = store.lastError
        } onChange: { [weak self] in
            Task { @MainActor in self?.applySettings() }
        }
        shortcuts.apply(store.settings.shortcuts)
        softwareUpdates.apply(store.settings)
        applyRegional()
        if timer != nil {
            scheduleHeartbeat()
        }
        applyInfoModules()
        // Hand edits of the file too. The model ignores changes to other settings.
        charging.settingsChanged()
        statusBar.apply(store.settings)
        monitor.developer.options = DeveloperOptions(settings: store.settings)
        applyDeveloperDisplayOptions()
        applyWidgetData()
        dock.apply(store.settings.dock)
        windowTiles.apply(store.settings.windowTiles)
        let shelfIsOn = store.settings.module(.shelf).map { $0.mode != .off } ?? false
        islandController.acceptsShelfDrops = shelfIsOn && store.settings.island.dropsOnShelf
        islandController.apply(store.settings.island)
        // Listeners that serve only kinds the island no longer reacts to stay off.
        let needs = store.settings.island.feedNeeds
        islandFeeds.apply(needs, downloadsPath: islandDownloadsPath)
        buildWatcher.setEnabled(needs.builds)
        focusWatcher.setEnabled(needs.focus) { [weak self] in self?.updateIsland() }
        islandFullScreen.watch(store.settings.island.watchesFullScreen)
        updateIsland()
        let sensorOptions = store.settings.module(.sensors)?.options ?? [:]
        monitor.temperatureSource = .shown(by: sensorOptions)
        monitor.trackedSensorGroups = Set(SensorGroupOptions(options: sensorOptions).shownGroups)
        Self.applyDockIcon(shows: store.settings.showsInDock)
        applyPolling()
        diagnostics.apply(keepsLog: store.settings.keepsDiagnosticLog, hasSettingsProblem: store.lastError != nil)
        monitor.activity.watch(store.settings.widgets.endpoints)
        updateDemand()
    }

    /// Goes first: the width of a menu bar item depends on these settings.
    private func applyInfoModules() {
        let settings = store.settings
        Format.temperatureUnit = settings.module(.sensors)?.options
            .choice(ItemOption.temperatureUnit, default: .system) ?? .system
        monitor.weather.apply(settings.weather)
        monitor.rates.apply(settings.rates)
        monitor.clipboard.apply(settings.clipboard)
        monitor.shelf.apply(ShelfSettings(options: settings.module(.shelf)?.options ?? [:]))
        clipboard.apply(settings.clipboard, isEnabled: settings.module(.clipboard)?.mode != .off)
    }

    /// Network modules ask only while they are in the bar or a panel can show them.
    private func isWanted(_ module: ModuleID) -> Bool {
        let mode = store.settings.module(module)?.mode
        return mode == .menuBar || (openPanel.isFull && mode != .off) || store.settings.dock.shownWidgets
            .contains(module)
    }

    private func updateDemand() {
        // Charts sample on every tick; other widgets read once a minute.
        let placed = systemWidgetKinds
        // What reads on every tick whatever the menu bar shows: charts on the desktop and the main window.
        let base = MonitorDemand(widgets: placed.filter(\.keepsHistory))
            .adding(visibleSection?.monitorDemand ?? MonitorDemand())
            // A panel that needs only a few readings asks for just those; any other asks for everything below.
            .adding(openPanel.readings)
        var demand = base
        // A widget in the Dock shows a live figure, just as a menu bar item does.
        let docked = store.settings.dock.shownWidgets
        let modes = store.settings.modules.filter { $0.mode == .menuBar }.map(\.id) + docked
        let everything = openPanel.isFull
        demand.liveApps = demand.liveApps || everything || isQuickQuitOpen
        demand.cpu = demand.cpu || everything || modes.contains(.cpu) || modes.contains(.overview)
        demand.memory = demand.memory || everything || modes.contains(.memory) || modes.contains(.overview)
        demand.network = demand.network || everything || modes.contains(.network)
        let overviewShowsDisk = modes.contains(.overview)
            && store.settings.module(.overview)?.options.flag(ItemOption.showsDisk, default: false) == true
        demand.disk = demand.disk || everything || modes.contains(.disk) || modes.contains(.eject) || overviewShowsDisk
        demand.battery = true
        demand.gpu = demand.gpu || everything || modes.contains(.gpu)
        demand.sensors = demand.sensors || everything || isSettingsOpen || modes.contains(.sensors)
            || modes.contains(.fans) || store.settings.alerts.isEnabled
        configureHardwareWidgetDemand(&demand, placed: placed, modes: modes)
        demand.sensorDetail = everything || isSettingsOpen ? .live : demand.sensorDetail
        demand.processes = demand.processes || everything
        // Only the menu bar and the Dock: slower metrics read at their own pace (owner's table, 2026-11-16).
        if !(everything || isSettingsOpen) {
            demand.paces = SampleKind.menuBarPaces(for: Set(modes)).filter { kind, _ in !base.wants(kind) }
        }
        // Menu Bar previews show developer readings; Overview only uses system metrics.
        demand.developerLive = everything || visibleSection == .menuBar
        demand.developer = store.settings.developerDemand(panelOpen: everything)
            .union(placed.compactMap(\.developerModule))
            .union(store.settings.hiding.isEnabled && store.settings.hiding.peeksOnVPN ? [.vpn] : [])
            .union(docked.intersection(ModuleID.developerCollected))
        // Only on request: the module is in the Hub by default, and the read may raise a Bluetooth prompt.
        demand.devices = placed.contains(.devices) || modes.contains(.deviceBatteries)
            || (placed.contains(.battery) && (!HardwareAvailability.current.hasBattery || widgetBatteryUsesAccessories))
        (demand.timeMachine, demand.networkApps) = (placed.contains(.timeMachine), placed.contains(.network))
        demand.nowPlaying = wantsNowPlaying
        demand.simulators = docked.contains(.simulators)
        monitor.nowPlaying.wantsLyrics = wantsLyrics
        monitor.nowPlaying.wantsQueueArtwork = wantsQueueArtwork
        monitor.demand = demand
        let wantsWeather = isWanted(.weather) || placed.contains(.weather) || placed.contains(.todayAtAGlance)
        monitor.weather.isActive = wantsWeather
        let locationModuleIsOn = store.settings.module(.weather).map { $0.mode != .off } ?? false
        let widgetLocation = placed.contains(.weather) && monitor.weather.widgetUsesCurrentLocation
        location.apply(isOn: widgetLocation || (store.settings.weather.useCurrentLocation
                && (wantsWeather || locationModuleIsOn)))
        monitor.rates.isActive = isWanted(.rates) || placed.contains(.rates)
    }

    func showIslandFromKeyboard() {
        islandController.openFromKeyboard()
    }

    func closePanels() {
        panels.closeTransient()
    }

    func closeQuickPaste() {
        clipboard.closeQuickPaste()
    }

    func closeQuickQuit() {
        quickQuit.close()
    }

    func isStatusItem(_ window: NSWindow) -> Bool {
        statusBar.owns(window)
    }

    func writeHeartbeat() {
        guard !pauseReasons.isPaused else { return }
        checkSystemWidgets()
        Task {
            let hasNewWidgets = await refreshSystemWidgetKinds()
            let kinds = systemWidgetKinds
            let docked = store.settings.dock.shownWidgets
            if kinds.contains(.endpoints) || docked.contains(.endpoints) {
                await monitor.activity.check(store.settings.widgets.endpoints)
            }
            if !kinds.isDisjoint(with: WidgetKind.githubKinds) || docked.contains(.github) {
                await monitor.activity.refreshGitHub(
                    includesDigest: kinds.contains(.github) || docked.contains(.github),
                    includesRuns: kinds.contains(.githubActions)
                )
            }
            await monitor.personal.refresh(store.settings.personalWidgets, for: kinds.union(WidgetKind.inDock(docked)))
            if store.settings.widgets.tracksScreenTime, !kinds.isDisjoint(with: WidgetKind.screenTimeKinds) {
                monitor.activity.flushScreenTime()
            }
            fans.refreshHelperState()
            await publishSystemWidgets()
            // A widget just added waits for its first reads, so it gets a second look instead of a full minute.
            if hasNewWidgets {
                monitor.refresh()
                try? await Task.sleep(for: .seconds(5))
                await publishSystemWidgets()
            }
        }
    }

    func publishSystemWidgets() async {
        await monitor.readForWidgets(systemWidgetKinds)
        guard writeWidgetSnapshot(onlyIfChanged: true), !systemWidgetKinds.isEmpty else { return }
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// True when widgets were added or removed. A failed call keeps the last answer: forgetting placed widgets
    /// would blank them.
    private func refreshSystemWidgetKinds() async -> Bool {
        guard let widgets = try? await WidgetCenter.shared.currentConfigurations() else { return false }
        let kinds = Set(widgets.compactMap { WidgetKind(rawValue: $0.kind) })
        let sourcesChanged = updateWidgetSourceSelection(widgets)
        guard kinds != systemWidgetKinds else {
            if sourcesChanged { updateDemand() }
            return false
        }
        systemWidgetKinds = kinds
        updateDemand()
        return true
    }

    /// The one place widget data comes together.
    private func makeWidgetSnapshot() -> WidgetSnapshot {
        let kinds = systemWidgetKinds
        var snapshot = monitor.widgetSnapshot(for: kinds)
        snapshot.commands = store.settings.widgets.commands
        snapshot.endpoints = store.settings.widgets.endpoints
        snapshot.gitSelected = widgetGitSelection
        snapshot.gitOptions = store.settings.widgets.git.resolved(
            reading: snapshot.git,
            moduleSelection: monitor.developer.options.gitRepository
        )
        if kinds.contains(.fans) {
            snapshot.fans = fans.widgetState
        }
        addModuleOptions(to: &snapshot, for: kinds)
        return snapshot
    }

    /// - Parameter onlyIfChanged: Skips the write when nothing but the date differs from the last one written
    ///   (a fresh copy still goes out every quarter of an hour). Returns false then, so no timeline is reloaded.
    @discardableResult
    func writeWidgetSnapshot(onlyIfChanged: Bool = false) -> Bool {
        var snapshot = makeWidgetSnapshot()
        // Has its own file, which changes with the track.
        snapshot.nowPlaying = nil
        if onlyIfChanged, !snapshotGate.isNeeded(snapshot) {
            PerfSignpost.event("WidgetSnapshot.skipped")
            return false
        }
        PerfSignpost.event("WidgetSnapshot.write")
        guard (try? SnapshotStore().write(snapshot, for: WidgetSnapshot.key)) != nil else { return false }
        snapshotGate.didWrite(snapshot)
        return true
    }
}

extension AppModel {
    func toggleCard(_ module: ModuleID, from window: NSWindow, room: CGSize, place: (CGSize) -> CGRect) {
        panels.toggleCard(module, from: window, room: room, place: place)
    }

    func hasCard(from window: NSWindow) -> Bool {
        panels.hasCard(from: window)
    }

    func open(_ destination: WidgetDestination) {
        switch destination {
        case let .module(module):
            showPanelAtPointer(module)
        case .widgetSettings:
            panels.closeTransient()
            showMainWindow(.widgets)
        case let .web(url):
            NSWorkspace.shared.open(url)
        }
    }
}

private extension AppModel {
    func showFirstRunWindow() {
        if store.isFileUnreadable {
            // Defaults are in effect and nothing is saved: say so instead of greeting a new user.
            settingsNavigation.selection = .general
            showMainWindow(.settings)
        } else if !store.settings.welcomeCompleted {
            settingsWindow.showWelcome()
        }
    }

    func applyPolling() {
        let options = store.settings.module(.cpu)?.options ?? [:]
        monitor.interval = TimeInterval(options.number(ItemOption.samplingSeconds, default: 2))
        monitor.slowsOnBattery = options.flag(ItemOption.slowsOnBattery, default: true)
        monitor.everyday.letsDisplaySleep = store.settings.module(.keepAwake)?.options
            .flag(ItemOption.letsDisplaySleep, default: false) ?? false
        monitor.sunPlaceID = store.settings.module(.sunMoon)?.options[ItemOption.sunPlace].flatMap { Int($0) }
        monitor.everyday.keepAwakeRule = KeepAwakeRule(options: store.settings.module(.keepAwake)?.options ?? [:])
        monitor.everyday.onTimerFinished = { [weak self] in self?.timerFinished($0) }
        monitor.worldClockOptions = WorldClockOptions(options: store.settings.module(.worldClocks)?.options ?? [:])
        monitor.agenda.todoOptions = TodoOptions(options: store.settings.module(.todos)?.options ?? [:])
        monitor.agenda.calendarOptions = CalendarOptions(options: store.settings.module(.calendar)?.options ?? [:])
        monitor.ejectOptions = EjectOptions(options: store.settings.module(.eject)?.options ?? [:])
        monitor.nowPlaying.options = NowPlayingOptions(options: store.settings.module(.nowPlaying)?.options ?? [:])
        applyHardwareChoices()
    }

    /// Only what is on screen counts, so the adapter process does not run for nothing.
    var wantsNowPlaying: Bool {
        // The island shows music only when Now Playing already runs for something else.
        isWanted(.nowPlaying) || nowPlaying.hasSystemWidget
    }

    /// Covers of the songs coming up come from the player, or are looked up online like lyrics are.
    var wantsQueueArtwork: Bool {
        guard store.settings.module(.nowPlaying)?.options[ModuleOption.onlineLyrics] != "false" else { return false }
        return wantsNowPlaying
    }

    var wantsLyrics: Bool {
        guard store.settings.module(.nowPlaying)?.options[ModuleOption.onlineLyrics] != "false" else { return false }
        return nowPlaying.hasSystemLyricsWidget
    }

    func checkSystemWidgets() {
        nowPlaying.checkSystemWidgets { [weak self] in self?.updateDemand() }
    }
}

/// Builds the models that talk to the privileged helper.
extension AppModel {
    /// The welcome again, from the Help menu.
    func showWelcome() {
        panels.closeTransient()
        settingsWindow.showWelcome()
    }

    /// Settings are sections of the main window: a module's options under Menu Bar, the rest under Settings.
    func showSettings(module: ModuleID? = nil) {
        panels.closeTransient()
        if module == .updates {
            mainWindow.show(.updates)
        } else if module == .keepAwake {
            // Its own page has the schedule and the apps, which the panel points to.
            settingsNavigation.selection = .keepAwake
            mainWindow.show(.settings)
        } else if let module, module.isDockOnly {
            showSettingsForDockOnly(module)
        } else if let module {
            settingsNavigation.selection = .module(module)
            mainWindow.show(.menuBar)
        } else {
            mainWindow.show(.settings)
        }
    }

    private func makeFans() -> FanControlModel {
        let sensors = fanSensors
        return FanControlModel(
            store: store,
            installer: FanHelperInstaller(),
            readSensors: { await sensors.sample() },
            // A desktop Mac has no battery, so no reading means mains power.
            isOnAC: { [weak self] in self?.monitor.battery?.isOnAC ?? true }
        )
    }

    private func makeCharging() -> ChargeControlModel {
        ChargeControlModel(
            store: store,
            installer: FanHelperInstaller(),
            // Reads only: which charging keys the SMC has. Nothing is written from the app.
            probe: { SMCClient().map { client in ChargeCapabilities.probe { client.read($0) } } ?? .none },
            readBattery: { await Task.detached { BatteryReader.sample() }.value },
            connect: { FanHelperConnection.privileged(onLost: $0) }
        )
    }
}
