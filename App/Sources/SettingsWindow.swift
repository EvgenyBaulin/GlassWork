import AppKit
import GlassWorkCore
import GlassWorkUI
import ServiceManagement
import SwiftUI
import UserNotifications

/// The first-launch welcome. Settings themselves are sections of the main window.
@MainActor
final class SettingsWindowController {
    private unowned let model: AppModel
    private var welcome: NSWindow?
    private var closeObserver: (any NSObjectProtocol)?

    init(model: AppModel) {
        self.model = model
    }

    func showWelcome() {
        let view = WelcomeView(
            store: model.store,
            openSettings: { [weak self] in self?.model.showSettings() },
            addWidgets: { [weak self] in self?.model.showMainWindow(.widgets) },
            finish: { [weak self] in self?.welcome?.close() }
        )
        let created = NSWindow(contentViewController: NSHostingController(rootView: view.appLocale()))
        created.title = loc("Welcome to GlassWork")
        created.styleMask = [.titled, .closable, .fullSizeContentView]
        created.titlebarAppearsTransparent = true
        created.center()
        created.isReleasedWhenClosed = false
        welcome = created
        // The red button closes the window without `finish`; its SwiftUI tree must go in both cases.
        closeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: created, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.releaseWelcome() }
        }
        NSApp.activate()
        created.makeKeyAndOrderFront(nil)
    }

    /// After the close finishes, so AppKit is done with the window; the next `showWelcome()` builds it again.
    private func releaseWelcome() {
        if let closeObserver { NotificationCenter.default.removeObserver(closeObserver) }
        closeObserver = nil
        DispatchQueue.main.async { [weak self] in
            guard let self, let window = welcome, !window.isVisible else { return }
            window.contentViewController = nil
            window.contentView = nil
            welcome = nil
        }
    }
}

typealias SettingsPage = SettingsDestination

@MainActor
@Observable
final class SettingsNavigation {
    var selection: SettingsPage = .menuBar
    /// Counts "Edit curves…" clicks. Each one opens the Curves tab, even if it was left.
    var fanCurveRequests = 0
    /// The search result last opened: its row stands out until the search is cleared.
    var openedResult: String?
}

/// Settings pages inside a main window section: a list of pages on the left, the chosen page on the right.
/// The Menu Bar section lists the modules; the Settings section lists everything else.
struct SettingsRoot: View {
    let section: MainSection
    let store: SettingsStore
    let monitor: SystemMonitor
    let fans: FanControlModel
    let shortcuts: ShortcutCenter
    let updates: UpdateController
    @Bindable var navigation: SettingsNavigation
    /// Opens another main window section, for a search result that lives there.
    let openSection: (MainSection) -> Void
    /// The menu bar's items by section, for the Hidden Bar tab.
    var hiddenBar: HiddenBarModel?
    @State private var query = ""
    @FocusState private var isSearching: Bool
    @State private var toast: SettingsToast?
    /// The older full page of Menu Bar settings (hiding, Hub), reached from the Options tab.
    @State private var showsAllMenuBarSettings = false

    var body: some View {
        if section == .menuBar {
            menuBarDetail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background { undoButtons }
                .overlay(alignment: .bottom) { toastView }
                .onAppear(perform: keepSelectionInSection)
        } else {
            settingsBody
        }
    }

    /// The Menu Bar section: the setup screen, or a full page reached from it.
    @ViewBuilder
    private var menuBarDetail: some View {
        if case let .module(id) = navigation.selection {
            fullPage {
                ModulePane(module: id, store: store, monitor: monitor)
            } back: {
                navigation.selection = .menuBar
            }
        } else if showsAllMenuBarSettings {
            fullPage { ModulesPane(store: store) } back: { showsAllMenuBarSettings = false }
        } else {
            MenuBarSetupSection(
                store: store,
                monitor: monitor,
                openOptions: { navigation.selection = .module($0) },
                openShortcuts: {
                    navigation.selection = .shortcuts
                    openSection(.settings)
                },
                openMore: { showsAllMenuBarSettings = true },
                didMove: { message in
                    show(SettingsToast(message: message, actionTitle: loc("Undo"), isUndo: true))
                },
                isAllowedInMenuBar: { MenuBarAllowanceReader.isAllowed },
                openMenuBarSettings: { PermissionReader.openSettings(.menuBar) },
                hiddenBar: hiddenBar
            )
        }
    }

    private func fullPage(@ViewBuilder _ page: () -> some View, back: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(loc("Menu Bar"), systemImage: "chevron.left", action: back)
                .buttonStyle(.link)
                .padding([.horizontal, .top], 12)
            page()
        }
    }

    /// The Settings section: the pages are switched from the window's header, the search sits above the page.
    private var settingsBody: some View {
        VStack(spacing: 0) {
            HStack {
                MainSearchField(text: $query, width: 280, placeholder: loc("Search settings"), focus: $isSearching)
                    .onSubmit {
                        if let first = SettingsIndex.search(query).first {
                            open(first.result)
                        }
                    }
                    .onChange(of: query) { _, new in
                        if new.isEmpty {
                            navigation.openedResult = nil
                        }
                    }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 24)
            .padding(.top, 12)
            if query.isEmpty {
                detail
                    .environment(\.settingsHighlight, navigation.openedResult)
                    .environment(\.pasteAccess, .app)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                SettingsSearchResults(
                    query: query, opened: navigation.openedResult, capturesWindowKeys: isSearching, open: open
                )
            }
        }
        .background { undoButtons }
        .overlay(alignment: .bottom) { toastView }
        .mainHeaderAccessory {
            SettingsSegmented([
                (SettingsPage.general, loc("General")),
                (SettingsPage.island, loc("Island")),
                (SettingsPage.keepAwake, loc("Keep Awake")),
                (SettingsPage.rates, loc("Rates")),
                (SettingsPage.fans, loc("Fans")),
                (SettingsPage.shortcuts, loc("Shortcuts")),
                (SettingsPage.permissions, loc("Permissions")),
                (SettingsPage.about, loc("About")),
            ], selection: $navigation.selection)
        }
        .onAppear(perform: keepSelectionInSection)
    }

    /// The selection is shared by both sections; each shows only its own pages.
    private func keepSelectionInSection() {
        guard Self.section(of: navigation.selection) != section else { return }
        navigation.selection = section == .menuBar ? .menuBar : .general
    }

    /// The main window section a settings page belongs to.
    static func section(of page: SettingsPage) -> MainSection {
        switch page {
        case .menuBar, .module: .menuBar
        case .widgets: .widgets
        case .dock: .dock
        case .windowTiles: .windowTiles
        case .general, .island, .keepAwake, .rates, .fans, .shortcuts, .permissions, .about: .settings
        }
    }

    @ViewBuilder
    private var toastView: some View {
        if let toast {
            SettingsToastView(toast) {
                if toast.isUndo {
                    undo()
                } else {
                    redo()
                }
            }
            .padding(.bottom, 16)
            .transition(.opacity)
            .id(toast.id)
            .task(id: toast.id) {
                try? await Task.sleep(for: .seconds(4))
                guard !Task.isCancelled else { return }
                withAnimation { self.toast = nil }
            }
        }
    }

    private func open(_ result: SettingsResult) {
        navigation.selection = result.destination
        navigation.openedResult = result.id
        let target = Self.section(of: result.destination)
        if target != section {
            openSection(target)
        }
    }

    /// Changes apply instantly; ⌘Z takes back the last one and ⇧⌘Z brings it back.
    private var undoButtons: some View {
        ZStack {
            Button("") { undo() }
                .keyboardShortcut("z")
                .disabled(store.undoStack.isEmpty)
            Button("") { redo() }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(store.redoStack.isEmpty)
        }
        .opacity(0)
    }

    private func undo() {
        guard let change = store.undo() else { return }
        show(SettingsToast(message: loc("Undone: \(change.title)"), actionTitle: loc("Redo"), isUndo: false))
    }

    private func redo() {
        guard let change = store.redo() else { return }
        show(SettingsToast(message: loc("Redone: \(change.title)"), actionTitle: loc("Undo"), isUndo: true))
    }

    private func show(_ new: SettingsToast) {
        withAnimation { toast = new }
    }

    @ViewBuilder
    private var detail: some View {
        switch navigation.selection {
        case .general: GeneralPane(store: store, updates: updates)
        case .island: IslandPane(store: store, monitor: monitor)
        case .keepAwake: KeepAwakeSettingsPane(store: store, monitor: monitor)
        case .rates: RatesSettingsPane(store: store, rates: monitor.rates)
        case .menuBar: ModulesPane(store: store)
        case let .module(id): ModulePane(module: id, store: store, monitor: monitor)
        case .shortcuts:
            ShortcutsPane(store: store, refused: shortcuts.refused) { shortcuts.setRecording($0) }
        case .widgets: WidgetsPane(store: store, personal: monitor.personal, activity: monitor.activity)
        case .dock: DockPane(store: store)
        case .fans:
            FansSettingsPane(
                control: fans,
                sample: monitor.sensors,
                isOnAC: monitor.battery?.isOnAC ?? true,
                showsCurves: navigation.fanCurveRequests > 0
            )
            .id(navigation.fanCurveRequests)
        case .windowTiles: WindowTilesPage(store: store, shortcuts: shortcuts)
        case .permissions: PermissionsPane(store: store, monitor: monitor)
        case .about: AboutPane()
        }
    }
}

struct ModulesPane: View {
    let store: SettingsStore

    /// A `List`, because rows only drag there: `onMove` does nothing inside a `Form`.
    var body: some View {
        List {
            Text(loc("In menu bar, Hub only or Off. Click a module in the sidebar for its options; drag to reorder."))
                .font(.caption)
                .foregroundStyle(.secondary)
            ModuleOrderSections(store: store)
            Section {
                HStack {
                    Button(loc("All to Hub")) { setAll(.hubOnly) }
                    Button(loc("All to menu bar")) { setAll(.menuBar) }
                    Button(loc("All off")) { setAll(.off) }
                    Spacer()
                    Button(loc("Reset order")) { store.update { $0.resetModuleOrder() } }
                    Button(loc("Restore defaults")) { store.update { $0.modules = AppSettings.defaultModules } }
                }
            }
            HubOptionRows(store: store)
            HidingRows(store: store)
        }
        .listStyle(.inset)
    }

    private func setAll(_ mode: ModuleMode) {
        store.update { settings in
            for index in settings.modules.indices where settings.modules[index].id.isAvailable {
                settings.modules[index].mode = mode
            }
        }
    }
}

struct ModulePane: View {
    let module: ModuleID
    let store: SettingsStore
    let monitor: SystemMonitor
    /// Read once: a Mac does not gain or lose its battery while Settings is open.
    private let hasBattery = HardwareAvailability.current.hasBattery
    @Environment(\.chargeControl) private var chargeControl

    private var lacksBattery: Bool {
        module == .battery && !hasBattery
    }

    private var style: Binding<DisplayStyle> {
        Binding(
            get: { store.settings.module(module)?.style ?? .figure },
            set: { value in store.update { $0.update(module) { $0.style = value } } }
        )
    }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 10) {
                    ModuleIcon(module, size: 32)
                    Text(module.title).font(.title3.weight(.semibold))
                    Spacer()
                    ModePicker(module: module, store: store).frame(width: 150)
                }
            }
            Section(loc("Display style")) {
                Picker(loc("Style"), selection: style) {
                    ForEach(DisplayStyle.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                LabeledContent(loc("Preview")) {
                    MenuBarItemView(
                        module: module,
                        style: style.wrappedValue,
                        numbers: store.settings.numberStyle,
                        options: options,
                        monitor: monitor
                    )
                }
            }
            if lacksBattery {
                Section {
                    Label(loc("This Mac has no battery"), systemImage: "battery.0percent")
                        .foregroundStyle(.secondary)
                }
            }
            Group {
                ModuleOptions(
                    module: module,
                    store: store,
                    agenda: monitor.agenda,
                    weather: monitor.weather,
                    everyday: monitor.everyday,
                    player: monitor.nowPlaying,
                    aiUsage: monitor.developer.aiUsage,
                    developerSnapshot: DeveloperSettingsSection.modules.contains(module)
                        ? monitor.widgetSnapshot(for: [.git, .containers, .devServers, .github]) : nil
                )
                ModuleOptionRows(module: module, store: store)
            }
            .disabled(lacksBattery)
            if module == .battery, hasBattery, let chargeControl {
                ChargingSettingsPane(control: chargeControl, battery: monitor.battery) {
                    NSWorkspace.shared
                        .open(URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension")!)
                }
            }
            if module == .sensors {
                SensorsMenuBarSection(selection: sensor, sample: monitor.sensors)
                SensorGroupsSection(store: store)
            }
            if module == .fans {
                FansMenuBarSection(showsEachFan: showsEachFan)
            }
            if module == .vpn, let netGuard = monitor.netGuard {
                Section { LiveNetworkProtectionRow(controller: netGuard) }
            }
        }
        .formStyle(.grouped)
    }

    private var options: [String: String] {
        store.settings.module(module)?.options ?? [:]
    }

    private var sensor: Binding<SensorChoice> {
        Binding(
            get: { .shown(by: options) },
            set: { value in store.update { $0.update(module) { $0.options[ModuleOption.sensor] = value.rawValue } } }
        )
    }

    private var showsEachFan: Binding<Bool> {
        Binding(
            get: { options[ModuleOption.fanFigure] == ModuleOption.eachFan },
            set: { value in
                let figure = value ? ModuleOption.eachFan : "average"
                store.update { $0.update(module) { $0.options[ModuleOption.fanFigure] = figure } }
            }
        )
    }
}

/// What the island reacts to, shows and keeps.
struct IslandPane: View {
    let store: SettingsStore
    let monitor: SystemMonitor

    var body: some View {
        SettingsPageScroll {
            IslandSettingsContent(
                settings: Binding(
                    get: { store.settings.island },
                    set: { value in store.update { $0.island = value } }
                ),
                shelfIsOn: store.settings.module(.shelf).map { $0.mode != .off } ?? false,
                calendars: monitor.agenda.calendars.filter {
                    CalendarOptions(options: store.settings.module(.calendar)?.options ?? [:]).shows($0)
                },
                calendarAccess: monitor.agenda.eventsAccess,
                places: monitor.weather.reports.filter(\.place.isCurrentLocation).map(\.place)
                    + store.settings.weather.places,
                devices: monitor.deviceBatteries.filter { $0.kind == .headphones }.map(\.name)
            )
        }
    }
}

struct GeneralPane: View {
    let store: SettingsStore
    let updates: UpdateController
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        SettingsPageScroll {
            SettingsGroup(loc("Startup")) {
                SettingsToggleRow(
                    loc("Launch at login"),
                    caption: loc("Adds GlassWork to Login Items"),
                    isOn: $launchAtLogin
                )
                .onChange(of: launchAtLogin) { _, enabled in
                    if enabled {
                        try? SMAppService.mainApp.register()
                    } else {
                        try? SMAppService.mainApp.unregister()
                    }
                }
                SettingsDivider()
                SettingsToggleRow(
                    loc("Show in Dock"),
                    caption: loc("Without the icon GlassWork keeps working from the menu bar"),
                    isOn: Binding(
                        get: { store.settings.showsInDock },
                        set: { value in store.update { $0.showsInDock = value } }
                    )
                )
            }
            GeneralRegionalSection(store: store)
            GeneralSessionSection(store: store)
            SettingsGroup(loc("Numbers")) {
                SettingsRow(loc("Menu bar figures"), height: 32) {
                    SettingsSegmented([
                        (NumberStyle.compact, loc("Compact")),
                        (NumberStyle.precise, loc("Precise")),
                    ], selection: Binding(
                        get: { store.settings.numberStyle },
                        set: { value in store.update { $0.numberStyle = value } }
                    ))
                }
            }
            SettingsGroup(loc("Notifications")) {
                SettingsToggleRow(loc("Notify about low battery and high temperature"), isOn: alertsEnabled)
            }
            GeneralUpdatesSection(updates: updates)
            DiagnosticLogSection(
                isOn: keepsLog,
                path: (DiagnosticLog.defaultURL.path(percentEncoded: false) as NSString).abbreviatingWithTildeInPath,
                size: DiagnosticLog.size(of: DiagnosticLog.defaultURL),
                reveal: { NSWorkspace.shared.activateFileViewerSelecting([DiagnosticLog.defaultURL]) },
                send: sendLog
            )
            SettingsFileSection(
                path: (SettingsFile.defaultURL.path(percentEncoded: false) as NSString).abbreviatingWithTildeInPath,
                backups: store.backups.list().map { backup in
                    SettingsBackupRow(id: backup.url.path(percentEncoded: false), title: backup.date.dateTimeText) {
                        if let settings = store.backups.load(backup) {
                            store.replace(with: settings)
                        }
                    }
                },
                error: store.lastError,
                isUnreadable: store.isFileUnreadable,
                restoreLastWorking: store.backups.newestWorking().map { working in
                    // No backup first: what is in memory is not what was in the damaged file.
                    { store.replace(with: working, backup: false) }
                },
                reveal: { NSWorkspace.shared.activateFileViewerSelecting([SettingsFile.defaultURL]) },
                reload: { store.reload() },
                export: exportSettings,
                importFile: importSettings,
                reset: confirmReset
            )
        }
    }
}

extension GeneralPane {
    /// Asks first. The backup is on by default, so a reset can always be walked back from the list below.
    func confirmReset() {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = loc("Reset all settings?")
        alert.informativeText = loc("Everything returns to its defaults. ⌘Z takes it back.")
        let backup = NSButton(checkboxWithTitle: loc("Save a backup first"), target: nil, action: nil)
        backup.state = .on
        backup.sizeToFit()
        alert.accessoryView = backup
        alert.addButton(withTitle: loc("Reset")).hasDestructiveAction = true
        alert.addButton(withTitle: loc("Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        store.replace(with: AppSettings(), backup: backup.state == .on)
    }

    func exportSettings() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "GlassWork Settings.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? SettingsFile(url: url).save(store.settings)
    }

    func importSettings() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url,
              let settings = try? SettingsFile(url: url).load()
        else { return }
        store.replace(with: settings)
    }

    var keepsLog: Binding<Bool> {
        Binding(
            get: { store.settings.keepsDiagnosticLog },
            set: { value in store.update { $0.keepsDiagnosticLog = value } }
        )
    }

    /// Opens a draft and stops there: sending it, and to whom, stays with the user.
    func sendLog() {
        guard let service = NSSharingService(named: .composeEmail) else { return }
        service.subject = loc("GlassWork diagnostic log")
        service.perform(withItems: [DiagnosticLog.defaultURL])
    }

    /// macOS asks for permission the first time this is turned on.
    var alertsEnabled: Binding<Bool> {
        Binding(
            get: { store.settings.alerts.isEnabled },
            set: { value in
                store.update { $0.alerts.isEnabled = value }
                if value {
                    UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
                }
            }
        )
    }
}
