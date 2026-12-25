import AppKit
import GlassWorkCore
import SwiftUI

struct IslandSourceSettings: View {
    @Binding var settings: IslandSettings
    var calendars: [CalendarChoice] = []
    var calendarAccess = DataAccess.notAsked
    var places: [WeatherPlace] = []
    var devices: [String] = []

    var body: some View {
        SettingsToggleRow(loc("Use shared calendars"), isOn: Binding(
            get: { settings.calendarIDs == nil },
            set: { settings.calendarIDs = $0 ? nil : calendars.map(\.id) }
        ))
        if let ids = settings.calendarIDs {
            CalendarChoiceList(
                access: calendarAccess, calendars: calendars,
                options: CalendarOptions().selecting(Set(ids), among: calendars)
            ) { calendar, shown in
                var ids = settings.calendarIDs ?? []
                ids.removeAll { $0 == calendar.id }
                if shown { ids.append(calendar.id) }
                settings.calendarIDs = ids
            }
        }
        SettingsDivider()
        SettingsRow(loc("Weather city"), caption: loc("Choose from cities already configured in Weather")) {
            Picker(loc("Weather city"), selection: $settings.weatherPlaceID) {
                Text(loc("Use global setting")).tag(nil as Int?)
                ForEach(places) { place in Text(place.name).tag(Optional(place.id)) }
                if let id = settings.weatherPlaceID, !places.contains(where: { $0.id == id }) {
                    Text(loc("Selected city is unavailable")).tag(Optional(id))
                }
            }
            .labelsHidden()
            .fixedSize()
        }
        SettingsDivider()
        SettingsRow(
            loc("Headphones"),
            caption: loc("Choose which connected devices can show headphone events")
        )
        if devices.isEmpty {
            SettingsNote(loc("Devices appear here once they have been connected."))
        }
        ForEach(devices, id: \.self) { name in
            SettingsToggleRow(name, isOn: Binding(
                get: { DeviceSelection(options: settings.deviceOptions).includes(name) },
                set: { included in
                    let selection = DeviceSelection(options: settings.deviceOptions)
                    settings.deviceOptions[ItemOption.excludedDevices] = selection.stored(
                        after: name, isIncluded: included
                    )
                }
            ))
        }
        SettingsDivider()
        SettingsRow(
            loc("Calendar selection uses the sources enabled in Calendar"),
            caption: loc("Mini widgets use these same sources; rates follow the shared Rates settings")
        )
        SettingsDivider()
        quietSettings
    }

    @ViewBuilder
    private var quietSettings: some View {
        SettingsToggleRow(loc("No automatic expansion in full screen"), isOn: $settings.quietInFullScreen)
        SettingsDivider()
        SettingsRow(
            loc("Quiet apps"),
            caption: loc("Keep events compact while one of these apps is in front")
        ) {
            Button(loc("Add App"), action: chooseApp).buttonStyle(.bordered)
        }
        ForEach(settings.quietApps, id: \.self) { id in
            SettingsRow(KeepAwakeApp(bundleID: id).name) {
                Button(loc("Remove")) { settings.quietApps.removeAll { $0 == id } }
                    .buttonStyle(.borderless)
            }
        }
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(filePath: "/Applications")
        panel.allowsMultipleSelection = true
        panel.prompt = loc("Add")
        guard panel.runModal() == .OK else { return }
        for id in panel.urls.compactMap({ Bundle(url: $0)?.bundleIdentifier }) where !settings.quietApps.contains(id) {
            settings.quietApps.append(id)
        }
    }
}
