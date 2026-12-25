import GlassWorkCore
import SwiftUI

public struct WeatherSettingsSection: View {
    private let store: SettingsStore
    private let weather: WeatherStore?

    public init(store: SettingsStore, weather: WeatherStore? = nil) {
        self.store = store
        self.weather = weather
    }

    public var body: some View {
        WeatherSettingsContent(
            settings: Binding(get: { store.settings.weather }, set: { value in store.update { $0.weather = value } }),
            locationStatus: weather?.locationStatus ?? .off,
            search: weather.map { store in { query in try await store.search(query) } }
        )
    }
}

struct WeatherSettingsContent: View {
    @Binding var settings: WeatherSettings
    var locationStatus = LocationStatus.off
    var search: ((String) async throws -> [WeatherPlace])?
    @State var showsAdvanced = false
    @State var searchFailed = false
    @State private var query = ""
    @State private var results: [WeatherPlace] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsGroup(loc("What to show")) {
                flag(loc("Feels like"), \.showsFeelsLike)
                SettingsDivider()
                flag(loc("Humidity"), \.showsHumidity)
                SettingsDivider()
                flag(loc("Wind"), \.showsWind)
                SettingsDivider()
                flag(loc("UV index"), \.showsUV)
                SettingsDivider()
                flag(loc("Precipitation"), \.showsPrecipitation)
                SettingsDivider()
                count(loc("Hours in the forecast"), selection: $settings.options.hours, choices: [3, 5, 6, 7, 12])
                SettingsDivider()
                count(loc("Days in the forecast"), selection: $settings.options.days, choices: [3, 5, 7])
            }
            SettingsGroup(loc("Source")) {
                SettingsToggleRow(loc("Use current location"), isOn: $settings.useCurrentLocation)
                if locationStatus == .denied {
                    SettingsRow(
                        loc("Location access is off"),
                        caption: loc("Allow location in System Settings or add a city below.")
                    )
                }
                SettingsDivider()
                TextField(loc("Search for a city"), text: $query, prompt: Text(loc("For example, Kazan")))
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel(loc("Search for a city"))
                    .padding(.vertical, 6)
                    .task(id: query) { await findCities() }
                if searchFailed {
                    SettingsRow(loc("Search is unavailable right now"))
                }
                ForEach(results) { place in
                    SettingsRow(place.name, caption: place.country) {
                        Button(loc("Add")) {
                            settings.places.append(place)
                            query = ""
                            results = []
                        }.disabled(settings.places.contains { $0.id == place.id })
                    }
                }
                if settings.places.isEmpty {
                    SettingsRow(loc("No saved cities"))
                }
                ForEach(settings.places) { place in
                    SettingsRow(place.name, caption: place.country) {
                        Button { move(place, by: -1) } label: { Image(systemName: "arrow.up") }
                            .help(loc("Move up")).disabled(settings.places.first?.id == place.id)
                        Button { move(place, by: 1) } label: { Image(systemName: "arrow.down") }
                            .help(loc("Move down")).disabled(settings.places.last?.id == place.id)
                        Button(loc("Remove")) { settings.places.removeAll { $0.id == place.id } }
                    }
                }
                SettingsNote(
                    loc("The first city appears in the menu bar. Edit each desktop widget to choose its own city.")
                )
            }
            SettingsGroup(loc("Appearance")) {
                SettingsRow(loc("Temperature")) {
                    SettingsPopUp([
                        ("shared", loc("Same as General settings")), ("system", loc("regional.system")),
                        ("celsius", "°C"), ("fahrenheit", "°F"),
                    ], selection: Binding(
                        get: { settings.options.temperature?.rawValue ?? "shared" },
                        set: { settings.options.temperature = TemperatureUnit(rawValue: $0) }
                    ))
                }
                SettingsDivider()
                SettingsRow(loc("Wind speed")) {
                    SettingsPopUp([
                        ("system", loc("regional.system")), ("metresPerSecond", loc("m/s")),
                        ("kilometresPerHour", loc("km/h")), ("milesPerHour", loc("mph")), ("knots", loc("knots")),
                    ], selection: Binding(
                        get: { settings.options.wind.rawValue },
                        set: { settings.options.wind = WeatherWindUnit(rawValue: $0) ?? .system }
                    ))
                }
                SettingsDivider()
                SettingsRow(loc("Precipitation unit")) {
                    SettingsPopUp([
                        ("millimetres", loc("Millimetres")), ("inches", loc("Inches")),
                    ], selection: Binding(
                        get: { settings.options.precipitation.rawValue },
                        set: { settings.options.precipitation = WeatherPrecipitationUnit(rawValue: $0) ?? .millimetres }
                    ))
                }
            }
            SettingsCard {
                DisclosureGroup(loc("Advanced"), isExpanded: $showsAdvanced) {
                    VStack(alignment: .leading, spacing: 0) {
                        SettingsRow(loc("Refresh every")) {
                            Picker(loc("Refresh every"), selection: $settings.refreshMinutes) {
                                ForEach(WeatherSettings.refreshChoices, id: \.self) {
                                    Text(loc("\($0) minutes")).tag($0)
                                }
                            }.labelsHidden().fixedSize()
                        }
                        SettingsNote(loc("Your location is used only to ask Open-Meteo for the forecast."))
                        Button(loc("Restore weather appearance")) { settings.options = WeatherOptions() }
                            .padding(.bottom, 8)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }.padding(.vertical, 8)
            }
        }
    }

    private func flag(_ title: String, _ path: WritableKeyPath<WeatherOptions, Bool>) -> some View {
        SettingsToggleRow(title, isOn: $settings.options[dynamicMember: path])
    }

    private func count(_ title: String, selection: Binding<Int>, choices: [Int]) -> some View {
        SettingsRow(title) {
            Picker(title, selection: selection) {
                Text(loc("As many as fit")).tag(-1)
                Text(loc("Hide")).tag(0)
                ForEach(choices, id: \.self) { Text(String($0)).tag($0) }
            }.labelsHidden().fixedSize()
        }
    }

    private func move(_ place: WeatherPlace, by step: Int) {
        guard let index = settings.places.firstIndex(where: { $0.id == place.id }),
              settings.places.indices.contains(index + step) else { return }
        settings.places.swapAt(index, index + step)
    }

    private func findCities() async {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= 2 else { results = []; return }
        try? await Task.sleep(for: .milliseconds(350))
        guard !Task.isCancelled, let search else { return }
        do {
            let found = try await search(text)
            guard !Task.isCancelled else { return }
            results = found
            searchFailed = false
        } catch {
            guard !Task.isCancelled else { return }
            results = []
            searchFailed = true
        }
    }
}
