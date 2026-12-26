@testable import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI

/// The Settings pages, composed from the package's views the way the app puts them together. Rows that live in the
/// app target (login item, Dock and widget extras, rates and appearance switches) cannot be drawn here.
@MainActor
enum SettingsPageSamples {
    nonisolated static let pages: [SettingsDestination] = [
        .general, .island, .keepAwake, .rates, .menuBar, .widgets, .dock, .fans, .windowTiles, .shortcuts,
        .permissions, .about,
    ]

    nonisolated static let modules = ModuleID.allCases.filter { !$0.isDockOnly }

    static func name(_ page: SettingsDestination) -> String {
        switch page {
        case .general: "general"
        case .island: "island"
        case .keepAwake: "keep-awake"
        case .rates: "rates"
        case .menuBar: "menu-bar"
        case .widgets: "widgets"
        case .dock: "dock"
        case .fans: "fans"
        case .windowTiles: "window-tiles"
        case .shortcuts: "shortcuts"
        case .permissions: "permissions"
        case .about: "about"
        case let .module(module): module.rawValue
        }
    }

    /// The Menu Bar and Dock pages have tabs; every tab is a picture of its own.
    static func tabs(_ page: SettingsDestination) -> [String] {
        switch page {
        case .menuBar: ["items", "hidden-bar", "options"]
        case .dock: DockTab.allCases.map(\.rawValue)
        case .fans: ["control", "curves"]
        case .general, .island, .keepAwake, .rates, .widgets, .windowTiles, .shortcuts, .permissions, .about, .module:
            [""]
        }
    }

    private static func settings(for page: SettingsDestination) -> SettingsStore {
        let store = Coverage.settings()
        // The Menu Bar list writes each item's figure, and uptime's is the time since this Mac booted.
        if page == .menuBar {
            store.update { $0.update(.uptime) { $0.mode = .off } }
        }
        return store
    }

    /// One exhaustive switch over the pages.
    @ViewBuilder
    // swiftlint:disable:next function_body_length
    static func view(_ page: SettingsDestination, tab: String) -> some View {
        let store = settings(for: page)
        let monitor = Coverage.monitor()
        switch page {
        case .general:
            general(store)
        case .island:
            SettingsPageScroll {
                IslandSettingsContent(
                    settings: .constant(store.settings.island), shelfIsOn: true, calendars: [],
                    calendarAccess: .notAsked, places: [], devices: []
                )
            }
        case .keepAwake:
            KeepAwakeSettingsPane(store: store, monitor: monitor)
        case .rates:
            RatesSettingsPane(store: store, rates: monitor.rates)
        case .menuBar:
            switch tab {
            case "items":
                MenuBarSetupView(
                    store: store, monitor: monitor, selection: .constant(.cpu), now: Coverage.now, openOptions: { _ in }
                )
            case "hidden-bar":
                HiddenBarListsView(model: HiddenBarModel(), isHidingOn: .constant(true))
            default:
                MenuBarOptionsView(store: store, monitor: monitor, now: Coverage.now, openShortcuts: {})
            }
        case .widgets:
            WidgetsSetupSection(
                store: store, snapshot: { WidgetSnapshot(date: Coverage.now) }, now: Coverage.now
            ) { EmptyView() }
        case .dock:
            DockSetupView(
                store: store, monitor: monitor, tab: DockTab(rawValue: tab) ?? .appearance,
                system: DockSystemOptions()
            )
        case .fans:
            FansSettingsPane(
                control: FanControlModel(store: store, installer: nil, readSensors: { nil }, isOnAC: { true }),
                sample: nil, isOnAC: true, showsCurves: tab == "curves"
            )
        case .windowTiles:
            WindowTilesPane(
                isEnabled: .constant(true), showsPreview: .constant(true), dragsToIsland: .constant(true),
                isTrusted: false, openAccessibilitySettings: {}
            )
        case .shortcuts:
            ShortcutsPane(store: store, refused: [], setRecording: { _ in })
        case .permissions:
            PermissionsPaneView(
                rows: [Permission.calendars, .reminders, .contacts, .location, .accessibility, .fullDiskAccess]
                    .map { PermissionRowModel(permission: $0, state: .notGranted) },
                open: { _ in }
            )
        case .about:
            AboutPageView(icon: Image(systemName: "app.fill"), version: "1.0", build: "100")
        case let .module(module):
            modulePage(module, store: store, monitor: monitor)
        }
    }

    private static func general(_: SettingsStore) -> some View {
        SettingsPageScroll {
            RegionalSection(
                settings: .constant(RegionalSettings()), temperature: .constant(.system), runningLanguage: .system
            )
            SessionRestoreSection(behavior: .constant(.withUndo))
            AutoUpdateSection(
                status: AutoUpdateStatus(
                    isInstalled: false, lastBuild: nil, nextCheck: Coverage.now, nextBuild: nil
                ),
                hasLog: false, usesLocalBuild: false, viewLog: {}
            ) {
                softwareUpdates
            }
            DiagnosticLogSection(
                isOn: .constant(false), path: "~/Library/Logs/GlassWork.log", size: 0, reveal: {}, send: {}
            )
        }
    }

    /// The rows the app's `SoftwareUpdatesSection` puts under the Updates heading, before the first check.
    @ViewBuilder
    private static var softwareUpdates: some View {
        SettingsToggleRow(
            loc("Check for updates automatically"),
            caption: loc("New versions come from GitHub. GlassWork checks once a day and asks before installing."),
            isOn: .constant(true)
        )
        SettingsDivider()
        SettingsRow(loc("Last update check")) {
            Text(loc("Never")).font(.system(size: 12)).foregroundStyle(.secondary)
        }
        SettingsDivider()
        SettingsButtonRow {
            SettingsButton(loc("Check for Updates…")) {}
        }
    }

    private static func modulePage(_ module: ModuleID, store: SettingsStore, monitor: SystemMonitor) -> some View {
        let style = module.shownStyle(store.settings.module(module)?.style ?? .figure)
        return Form {
            Section {
                ModuleHeader(module) { EmptyView() }
            }
            Section(loc("Display style")) {
                Picker(loc("Style"), selection: .constant(style)) {
                    ForEach(module.supportedStyles, id: \.self) { Text($0.title).tag($0) }
                }
                // These two write today's date and the time since boot, which no committed picture can hold.
                if module != .date, module != .uptime {
                    LabeledContent(loc("Preview")) {
                        MenuBarItemView(
                            module: module, style: style, numbers: .compact, monitor: monitor, fitsContent: true
                        )
                    }
                }
            }
            moduleSections(module, store: store, monitor: monitor)
            if HardwareDisplayOptions.modules.contains(module) {
                HardwareSettingsSection(
                    module: module, store: store, sensors: monitor.sensors, devices: monitor.knownDeviceBatteries
                )
            } else {
                ModuleOptionRows(module: module, store: store)
            }
            ModuleScopeNote(module: module)
        }
        .formStyle(.grouped)
        .settingsSectionsInForm()
    }

    @ViewBuilder
    private static func moduleSections(_ module: ModuleID, store: SettingsStore, monitor: SystemMonitor) -> some View {
        switch module {
        case .calendar, .endsIn:
            CalendarChoiceSection(agenda: monitor.agenda, store: store, showsScopeNote: false)
        case .todos: TodoListSection(agenda: monitor.agenda, store: store)
        case .weather: WeatherSettingsSection(store: store, weather: monitor.weather)
        case .worldClocks: WorldClockSettingsSection(store: store, everyday: monitor.everyday)
        case .clipboard: ClipboardSettingsSection(store: store)
        case .nowPlaying: NowPlayingSettingsSection(store: store, player: monitor.nowPlaying)
        case .sunMoon: SunPlaceSection(store: store)
        case .aiUsage: AIUsageSettingsSection(store: store)
        case _ where DeveloperSettingsSection.modules.contains(module):
            DeveloperSettingsSection(module: module, store: store)
        case _ where ModuleID.developerCollected.contains(module):
            DeveloperOptionsSection(module: module, store: store)
        default: EmptyView()
        }
    }
}
