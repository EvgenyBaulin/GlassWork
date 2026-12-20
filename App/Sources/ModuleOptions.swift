import GlassWorkCore
import GlassWorkUI
import SwiftUI

/// The sections a module adds to its Settings page.
struct ModuleOptions: View {
    let module: ModuleID
    let store: SettingsStore
    let agenda: AgendaStore
    let aiUsage: AIUsageReading?

    var body: some View {
        switch module {
        case .calendar, .endsIn: CalendarChoiceSection(agenda: agenda, store: store)
        case .todos: TodoListSection(agenda: agenda, store: store)
        case .weather: WeatherOptions(store: store)
        case .rates: RatesOptions(store: store)
        case .clipboard: ClipboardOptions(store: store)
        case .nowPlaying: NowPlayingOptions(store: store)
        case .sunMoon: SunPlaceSection(store: store)
        case .deviceBatteries: DeviceChoiceSection(store: store)
        case .appearance: AppearanceOptions(store: store)
        case .aiUsage:
            AIToolStatusSection(reading: aiUsage)
            AISourceFolderSection(store: store)
            DeveloperOptionsSection(module: module, store: store)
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

private struct NowPlayingOptions: View {
    let store: SettingsStore

    private var options: [String: String] {
        store.settings.module(.nowPlaying)?.options ?? [:]
    }

    private func set(_ key: String, _ value: String) {
        store.update { $0.update(.nowPlaying) { $0.options[key] = value } }
    }

    private var maxWidth: Binding<Double> {
        Binding(
            get: { options[ModuleOption.maxWidth].flatMap(Double.init) ?? ModuleOption.defaultMaxWidth },
            set: { set(ModuleOption.maxWidth, String(Int($0))) }
        )
    }

    private var hidesWhenIdle: Binding<Bool> {
        Binding(
            get: { options[ModuleOption.hideWhenIdle] != "false" },
            set: { set(ModuleOption.hideWhenIdle, $0 ? "true" : "false") }
        )
    }

    private var findsLyrics: Binding<Bool> {
        Binding(
            get: { options[ModuleOption.onlineLyrics] != "false" },
            set: { set(ModuleOption.onlineLyrics, $0 ? "true" : "false") }
        )
    }

    var body: some View {
        Section(loc("Now Playing")) {
            LabeledContent(loc("Max width")) {
                HStack {
                    Slider(value: maxWidth, in: 80 ... 400, step: 10)
                    Text(loc("\(Int(maxWidth.wrappedValue)) pt")).monospacedDigit().foregroundStyle(.secondary)
                }
            }
            Toggle(loc("Hide when nothing is playing"), isOn: hidesWhenIdle)
            Toggle(isOn: findsLyrics) {
                Text(loc("Find lyrics online"))
                Text(loc("For the Lyrics widget. Sends the song, artist and album to lrclib.net."))
            }
        }
    }
}

private struct WeatherOptions: View {
    let store: SettingsStore

    private var useLocation: Binding<Bool> {
        Binding(
            get: { store.settings.weather.useCurrentLocation },
            set: { value in store.update { $0.weather.useCurrentLocation = value } }
        )
    }

    private var refreshMinutes: Binding<Int> {
        Binding(
            get: { store.settings.weather.refreshMinutes },
            set: { value in store.update { $0.weather.refreshMinutes = value } }
        )
    }

    private func intervalTitle(_ minutes: Int) -> String {
        switch minutes {
        case 15: loc("15 minutes")
        case 30: loc("30 minutes")
        case 60: loc("1 hour")
        case 180: loc("3 hours")
        default: loc("\(minutes) minutes")
        }
    }

    var body: some View {
        Section(loc("Weather")) {
            Toggle(loc("Use current location"), isOn: useLocation)
            Picker(loc("Refresh every"), selection: refreshMinutes) {
                ForEach(WeatherSettings.refreshChoices, id: \.self) { Text(intervalTitle($0)).tag($0) }
            }
            Text(loc("macOS asks for access when this is turned on. Cities are managed in the panel."))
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

private struct ClipboardOptions: View {
    let store: SettingsStore
    @State private var newApp = ""

    private func binding<Value>(_ path: WritableKeyPath<ClipboardSettings, Value>) -> Binding<Value> {
        Binding(
            get: { store.settings.clipboard[keyPath: path] },
            set: { value in store.update { $0.clipboard[keyPath: path] = value } }
        )
    }

    /// Asks macOS for Accessibility only when the switch goes on.
    private var pasteOnClick: Binding<Bool> {
        Binding(
            get: { store.settings.clipboard.pasteOnClick },
            set: { value in
                store.update { $0.clipboard.pasteOnClick = value }
                if value, !Accessibility.isTrusted {
                    Task { await PermissionAsker.fix(.accessibility, isNotAsked: false) }
                }
            }
        )
    }

    var body: some View {
        Section(loc("History")) {
            Toggle(loc("Keep a clipboard history"), isOn: binding(\.isRecording))
            Stepper(value: binding(\.retentionDays), in: 1 ... 365) {
                Text(loc("Keep for \(store.settings.clipboard.retentionDays) days"))
            }
            Picker(loc("History size"), selection: binding(\.historyLimit)) {
                ForEach(ClipboardSettings.historyLimits, id: \.self) { Text(loc("\($0) items")).tag($0) }
            }
            Toggle(loc("Show the last item in the menu bar"), isOn: binding(\.showsLastItem))
            Text(loc("Stored on this Mac, not encrypted. Pinned items are kept until you delete them."))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        Section(loc("Pasting")) {
            Toggle(loc("Paste on click"), isOn: pasteOnClick)
            Toggle(loc("Paste as plain text by default"), isOn: binding(\.pastesPlainByDefault))
            if store.settings.clipboard.pasteOnClick, !Accessibility.isTrusted {
                LabeledContent(loc("Needs Accessibility")) {
                    Button(loc("Open System Settings")) { Accessibility.openSettings() }
                }
            }
        }
        Section(loc("Never record from these apps")) {
            KeyboardNavigationRows(store.settings.clipboard.excludedApps, id: \.self, activate: { app in
                store.update { $0.clipboard.excludedApps.removeAll { $0 == app } }
            }) { app in
                HStack {
                    Text(app).font(.system(size: 12, design: .monospaced))
                    Spacer()
                    Button(loc("Remove")) {
                        store.update { $0.clipboard.excludedApps.removeAll { $0 == app } }
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                }
            }
            HStack {
                TextField(loc("Bundle identifier"), text: $newApp).onSubmit(addApp)
                Button(loc("Add"), action: addApp).disabled(newApp.isEmpty)
            }
        }
    }

    private func addApp() {
        let app = newApp.trimmingCharacters(in: .whitespaces)
        guard !app.isEmpty, !store.settings.clipboard.excludedApps.contains(app) else { return }
        store.update { $0.clipboard.excludedApps.append(app) }
        newApp = ""
    }
}
