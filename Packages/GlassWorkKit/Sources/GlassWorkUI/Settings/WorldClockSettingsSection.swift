import GlassWorkCore
import SwiftUI

public struct WorldClockSettingsSection: View {
    private let store: SettingsStore
    private let everyday: EverydayStore?

    public init(store: SettingsStore, everyday: EverydayStore? = nil) {
        self.store = store
        self.everyday = everyday
    }

    public var body: some View {
        WorldClockSettingsContent(
            cities: everyday?.data.cities ?? [],
            values: Binding(
                get: { store.settings.module(.worldClocks)?.options ?? [:] },
                set: { value in store.update { $0.update(.worldClocks) { $0.options = value } } }
            ),
            changeCities: { cities in everyday?.update { $0.cities = cities } }
        )
    }
}

struct WorldClockSettingsContent: View {
    let cities: [WorldCity]
    @Binding var values: [String: String]
    var changeCities: ([WorldCity]) -> Void = { _ in }
    @State var showsAdvanced = false
    @State private var query = ""

    private var options: WorldClockOptions { WorldClockOptions(options: values) }
    private var matches: [String] {
        guard query.count >= 2 else { return [] }
        return Array(TimeZone.knownTimeZoneIdentifiers.filter { zone in
            zone.localizedCaseInsensitiveContains(query.replacing(" ", with: "_")) && !cities.contains { $0.id == zone }
        }.prefix(6))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsGroup(loc("What to show")) {
                flag(loc("Show city labels"), key: "clockShowLabels")
                SettingsDivider()
                flag(loc("Show date"), key: "clockShowDate")
                SettingsDivider()
                flag(loc("Show UTC offset"), key: "clockShowOffset")
                SettingsDivider()
                flag(loc("Show working hours"), key: "clockShowWorkingHours", fallback: false)
            }
            SettingsGroup(loc("Data")) {
                SettingsRow(loc("Main clock city")) {
                    SettingsPopUp(
                        [("", loc("Local"))] + cities.map { ($0.id, options.label(for: $0)) },
                        selection: Binding(
                            get: { cities.contains { $0.id == options.primaryCityID } ? options.primaryCityID : "" },
                            set: { values["clockPrimaryCity"] = $0 }
                        )
                    )
                }
                if !options.primaryCityID.isEmpty, !cities.contains(where: { $0.id == options.primaryCityID }) {
                    SettingsRow(
                        loc("Source is no longer available"),
                        caption: loc("Using local time until you choose another city.")
                    )
                }
                SettingsDivider()
                TextField(loc("Search for a time zone"), text: $query)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel(loc("Search for a time zone"))
                    .padding(.vertical, 6)
                ForEach(matches, id: \.self) { zone in
                    SettingsRow(zone.replacing("_", with: " ")) {
                        Button(loc("Add")) {
                            let name = zone.split(separator: "/").last.map(String.init) ?? zone
                            changeCities(cities + [WorldCity(name: name.replacing("_", with: " "), timeZone: zone)])
                            query = ""
                        }
                    }
                }
                if cities.isEmpty { SettingsRow(loc("No saved cities")) }
                ForEach(cities) { city in
                    SettingsRow(city.name, caption: city.timeZone) {
                        TextField(
                            loc("City label"),
                            text: binding("clockLabel:" + city.id, ""),
                            prompt: Text(city.name)
                        )
                        .textFieldStyle(.roundedBorder).frame(width: 140)
                        Button { move(city, by: -1) } label: { Image(systemName: "arrow.up") }
                            .help(loc("Move up")).disabled(cities.first?.id == city.id)
                        Button { move(city, by: 1) } label: { Image(systemName: "arrow.down") }
                            .help(loc("Move down")).disabled(cities.last?.id == city.id)
                        Button(loc("Remove")) { changeCities(cities.filter { $0.id != city.id }) }
                    }
                }
            }
            SettingsGroup(loc("Appearance")) {
                SettingsRow(loc("Clock format")) {
                    SettingsPopUp([
                        ("system", loc("Use regional settings")), ("twelveHour", loc("12-hour")),
                        ("twentyFourHour", loc("24-hour")),
                    ], selection: binding("clockFormat", "system"))
                }
                SettingsDivider()
                SettingsRow(loc("Seconds")) {
                    SettingsPopUp([
                        ("automatic", loc("Automatic")), ("show", loc("Show")), ("hide", loc("Hide")),
                    ], selection: binding("clockSeconds", "automatic"))
                }
                SettingsDivider()
                flag(loc("Show two cities in the menu bar"), key: ItemOption.showsTwoCities, fallback: false)
            }
            SettingsCard {
                DisclosureGroup(loc("Advanced"), isExpanded: $showsAdvanced) {
                    VStack(alignment: .leading, spacing: 0) {
                        SettingsRow(loc("Working day starts")) { hourPicker("clockWorkStart", fallback: 9) }
                        SettingsRow(loc("Working day ends")) { hourPicker("clockWorkEnd", fallback: 18) }
                        SettingsNote(loc("Working hours follow each city's local time and daylight saving time."))
                        SettingsNote(loc("System widgets may update seconds less often."))
                        Button(loc("Restore clock defaults")) { values = WorldClockOptions.resetting(values) }
                            .padding(.bottom, 8)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }.padding(.vertical, 8)
            }
        }
    }

    private func flag(_ title: String, key: String, fallback: Bool = true) -> some View {
        SettingsToggleRow(title, isOn: Binding(
            get: { values.flag(key, default: fallback) }, set: { values[key] = String($0) }
        ))
    }

    private func binding(_ key: String, _ fallback: String) -> Binding<String> {
        Binding(get: {
            switch key {
            case "clockFormat": options.format.rawValue
            case "clockSeconds": options.seconds.rawValue
            case "clockWorkStart": String(options.workStart)
            case "clockWorkEnd": String(options.workEnd)
            default: values[key] ?? fallback
            }
        }, set: { values[key] = $0 })
    }

    private func hourPicker(_ key: String, fallback: Int) -> some View {
        Picker(key, selection: binding(key, String(fallback))) {
            ForEach(0 ..< 24, id: \.self) { Text(String(format: "%02d:00", $0)).tag(String($0)) }
        }.labelsHidden().fixedSize()
    }

    private func move(_ city: WorldCity, by step: Int) {
        guard let index = cities.firstIndex(where: { $0.id == city.id }),
              cities.indices.contains(index + step) else { return }
        var result = cities
        result.swapAt(index, index + step)
        changeCities(result)
    }
}
