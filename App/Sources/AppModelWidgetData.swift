import AppIntents
import Foundation
import GlassWorkCore
import WidgetKit

struct AppWidgetOptionsImport: AppIntentsPackage {
    static var includedPackages: [any AppIntentsPackage.Type] { [WidgetOptionsPackage.self] }
}

/// The choices in Settings that change what the widgets show.
extension AppModel {
    private static let sunAppearance = SunAppearanceScheduler()

    /// Appearance follows the sun by the place Sun and Moon uses: a city in Weather, or the current location.
    func applySunAppearance() {
        let follows = store.settings.module(.appearance)?.options.flag(ItemOption.followsSun, default: false) ?? false
        Self.sunAppearance.apply(isOn: follows && store.settings.module(.appearance)?.mode != .off) { [weak self] in
            self?.monitor.sunPlace
        }
    }

    func applyWidgetData() {
        applySunAppearance()
        let widgets = store.settings.widgets
        commandOutputs.keepOnly(Set(widgets.commands.map(\.id)))
        monitor.activity.onScreenTimeReset = { [weak self] in
            Task { @MainActor in await self?.publishSystemWidgets() }
        }
        monitor.activity.configureScreenTime(
            dayStartHour: widgets.dayStartHour,
            excluded: monitor.activity.screenTime.excluded
        )
        monitor.wordOfDay.onFilled = { [weak self] in
            Task { @MainActor in await self?.publishSystemWidgets() }
        }
        DictionaryCatalog.shared.load { [weak self] in self?.applyWidgetData() }
        monitor.wordOfDay.apply(widgets.wordOfDay, installed: DictionaryCatalog.shared.installed)
    }

    /// Starts the timer again when the refresh choice in Settings changed.
    func scheduleHeartbeat() {
        let seconds = store.settings.widgets.heartbeatSeconds
        guard seconds != heartbeatSeconds else { return }
        heartbeatSeconds = seconds
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: TimeInterval(seconds), repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.writeHeartbeat() }
        }
        timer?.tolerance = TimerTolerance.forInterval(TimeInterval(seconds))
    }
}

/// The dictionaries on this Mac. Looking for them reads folders, so the first look runs off the main thread;
/// until it ends only the system default is offered.
@MainActor
final class DictionaryCatalog {
    static let shared = DictionaryCatalog()

    private(set) var installed: [SystemDictionary] = []
    private var isLoading = false

    /// Starts the scan once and calls `done` when it has finished.
    func load(done: @escaping @MainActor () -> Void) {
        guard !isLoading else { return }
        isLoading = true
        Task {
            installed = await Task.detached { SystemDictionaries.installed() }.value
            done()
        }
    }
}

extension AppModel {
    /// What the widgets take from module settings: the rate unit of Network and the ranking of Top Apps.
    func addModuleOptions(to snapshot: inout WidgetSnapshot, for kinds: Set<WidgetKind>) {
        let order = monitor.developer.options.gitDisplay.repositories
        snapshot.gitOptions?.repositoryOrder = order.isEmpty ? nil : order
        if kinds.contains(.network) {
            let options = store.settings.module(.network)?.options ?? [:]
            snapshot.networkDetails?.usesBits = options.choice(ItemOption.rateUnit, default: RateUnit.bytes) == .bits
        }
        if kinds.contains(.topApps) {
            let options = TopAppsOptions(options: store.settings.module(.cpu)?.options ?? [:])
            monitor.addTopApps(options: options, to: &snapshot)
        }
    }
}

extension AppModel {
    /// A configuration edit can change the required sources without changing the set of widget kinds.
    func updateWidgetSourceSelection(_ widgets: [WidgetInfo]) -> Bool {
        let calendarKinds: Set<WidgetKind> = [.upNext, .todayAtAGlance, .calendarMonth]
        let calendars = widgets.filter { WidgetKind(rawValue: $0.kind).map(calendarKinds.contains) == true }
        let ids = Set(calendars.flatMap {
            $0.widgetConfigurationIntent(of: CalendarWidgetIntent.self)?.selection.calendarIDs ?? []
        })
        monitor.agenda.configureWidgets(
            calendarIDs: ids,
            includesMonth: calendars.contains { $0.kind == WidgetKind.calendarMonth.rawValue }
        )
        let taskLists = Set(widgets.filter { $0.kind == WidgetKind.todo.rawValue }.flatMap {
            $0.widgetConfigurationIntent(of: TasksWidgetIntent.self)?.selection.todoListIDs ?? []
        })
        monitor.agenda.configureTaskWidgets(listIDs: taskLists)
        let usesLocation = widgets.contains {
            $0.kind == WidgetKind.weather.rawValue
                && $0.widgetConfigurationIntent(of: WeatherWidgetIntent.self)?.selection.weatherCityID
                == WeatherPlace.currentLocationID
        }
        let accessories = widgets.contains {
            $0.kind == WidgetKind.battery.rawValue
                && !($0.widgetConfigurationIntent(of: DevicesWidgetIntent.self)?.selection.hardware.deviceIDs ?? [])
                .isEmpty
        }
        let changed = monitor.weather
            .widgetUsesCurrentLocation != usesLocation || widgetBatteryUsesAccessories != accessories
        widgetBatteryUsesAccessories = accessories
        monitor.weather.widgetUsesCurrentLocation = usesLocation
        return changed
    }
}

extension AppModel {
    func applyDeveloperDisplayOptions() {
        monitor.activity
            .displayOptions = DeveloperDisplayOptions(options: store.settings.module(.github)?.options ?? [:])
        monitor.simulators
            .displayOptions = DeveloperDisplayOptions(options: store.settings.module(.simulators)?.options ?? [:])
    }
}
