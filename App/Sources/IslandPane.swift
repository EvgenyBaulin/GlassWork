import GlassWorkCore
import GlassWorkUI
import SwiftUI

/// What the island reacts to, shows and keeps.
struct IslandPane: View {
    let store: SettingsStore
    let monitor: SystemMonitor
    let openShortcuts: () -> Void
    @State private var isTrusted = Accessibility.isTrusted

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
                devices: monitor.deviceBatteries.filter { $0.kind == .headphones }.map(\.name),
                windows: IslandWindowsControls(
                    tiles: Binding(
                        get: { store.settings.windowTiles },
                        set: { value in store.update { $0.windowTiles = value } }
                    ),
                    isTrusted: isTrusted,
                    openShortcuts: openShortcuts,
                    openAccessibilitySettings: Accessibility.openSettings
                )
            )
        }
        .task {
            // macOS does not announce the change, and this page is where people wait for it.
            while !Task.isCancelled {
                isTrusted = Accessibility.isTrusted
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }
}
