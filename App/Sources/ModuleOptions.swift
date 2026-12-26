import GlassWorkCore
import GlassWorkUI
import SwiftUI

/// The sections a module adds to its Settings page.
struct ModuleOptions: View {
    let module: ModuleID
    let store: SettingsStore
    let agenda: AgendaStore
    let weather: WeatherStore
    let everyday: EverydayStore
    let player: NowPlayingStore
    let aiUsage: AIUsageReading?
    var developerSnapshot: WidgetSnapshot?

    var body: some View {
        switch module {
        case .calendar, .endsIn: CalendarChoiceSection(agenda: agenda, store: store, showsScopeNote: false)
        case .todos: TodoListSection(agenda: agenda, store: store)
        case .weather: WeatherSettingsSection(store: store, weather: weather)
        case .worldClocks: WorldClockSettingsSection(store: store, everyday: everyday)
        case .updates:
            UpdatesSettingsContent(settings: Binding(
                get: { store.settings.updates }, set: { value in store.update { $0.updates = value } }
            ))
        case .rates: RatesOptions(store: store)
        case .clipboard: ClipboardSettingsSection(store: store)
        case .nowPlaying: NowPlayingSettingsSection(store: store, player: player)
        case .sunMoon: SunPlaceSection(store: store)
        case .deviceBatteries: EmptyView()
        case .appearance: AppearanceOptions(store: store)
        case .aiUsage:
            AIUsageSettingsSection(store: store, reading: aiUsage)
        case _ where DeveloperSettingsSection.modules.contains(module):
            DeveloperSettingsSection(module: module, store: store, snapshot: developerSnapshot)
        case _ where ModuleID.developerCollected.contains(module):
            DeveloperOptionsSection(module: module, store: store)
        default: EmptyView()
        }
    }
}

/// Whether the light or dark look follows the sun. It needs a place, so without one the switch is off and says why.
private struct AppearanceOptions: View {
    let store: SettingsStore

    private var hasPlace: Bool {
        store.settings.weather.useCurrentLocation || !store.settings.weather.places.isEmpty
    }

    var body: some View {
        Section {
            Toggle(loc("Follow sunrise and sunset"), isOn: Binding(
                get: { hasPlace && store.settings.module(.appearance)?.options.flag(
                    ItemOption.followsSun,
                    default: false
                ) == true },
                set: { value in
                    store.update { $0.update(.appearance) { $0.options[ItemOption.followsSun] = value ? "true" : nil } }
                }
            ))
            .disabled(!hasPlace)
            Text(
                hasPlace
                    ? loc("Switches to dark after sunset and to light after sunrise.")
                    : loc("Add a city in Weather or turn on current location to follow the sun.")
            )
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }
}

private struct RatesOptions: View {
    let store: SettingsStore

    private var isMonochrome: Binding<Bool> {
        Binding(
            get: { store.settings.rates.isMonochrome },
            set: { value in store.update { $0.rates.isMonochrome = value } }
        )
    }

    /// Zero stands for Auto, which a picker can tag but the settings keep as nil.
    private var decimalPlaces: Binding<Int> {
        Binding(
            get: { store.settings.rates.decimalPlaces ?? 0 },
            set: { value in store.update { $0.rates.decimalPlaces = value == 0 ? nil : value } }
        )
    }

    var body: some View {
        Section(loc("Rates")) {
            Toggle(loc("Monochrome day change in the menu bar"), isOn: isMonochrome)
            Picker(loc("Decimal places"), selection: decimalPlaces) {
                Text(loc("Auto")).tag(0)
                ForEach(RatesSettings.decimalChoices, id: \.self) { Text("\($0)").tag($0) }
            }
        }
    }
}
