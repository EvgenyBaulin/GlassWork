import GlassWorkCore
import SwiftUI

/// Settings shared by every entry point to the island.
public struct IslandSettingsContent: View {
    @Binding private var settings: IslandSettings
    private let shelfIsOn: Bool
    private var calendars: [CalendarChoice] = []
    private var calendarAccess = DataAccess.notAsked
    private var places: [WeatherPlace] = []
    private var devices: [String] = []
    @State private var showsSources = false
    @State private var showsCompactChoices = false
    @State private var showsAdvanced = false

    public init(
        settings: Binding<IslandSettings>, shelfIsOn: Bool,
        calendars: [CalendarChoice] = [], calendarAccess: DataAccess = .notAsked,
        places: [WeatherPlace] = [], devices: [String] = []
    ) {
        _settings = settings
        self.shelfIsOn = shelfIsOn
        self.calendars = calendars
        self.calendarAccess = calendarAccess
        self.places = places
        self.devices = devices
    }

    init(settings: Binding<IslandSettings>, shelfIsOn: Bool, showsAdvanced: Bool, showsCompactChoices: Bool) {
        _settings = settings
        self.shelfIsOn = shelfIsOn
        _showsAdvanced = State(initialValue: showsAdvanced)
        _showsSources = State(initialValue: showsAdvanced)
        _showsCompactChoices = State(initialValue: showsCompactChoices)
    }

    static var groups: [(title: String, kinds: [IslandEventKind])] {
        [
            (loc("Reacts to: your day"), [.meeting, .inProgress, .timers, .focus, .nowPlaying, .weather]),
            (
                loc("Reacts to: your Mac"),
                [.systemAlert, .charging, .keepAwake, .volume, .airPods, .copied, .downloads, .shelfDrop]
            ),
            (loc("Reacts to: network and development"), [.network, .build, .devServers]),
        ]
    }

    static var eventKinds: [IslandEventKind] { groups.flatMap(\.kinds) }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsGroup(loc("Island")) {
                SettingsToggleRow(
                    loc("Island"), caption: loc("Shows what is happening around the camera notch"),
                    isOn: $settings.isEnabled
                )
            }
            Group {
                IslandBehaviourSettings(settings: $settings)
                SettingsGroup(loc("What to show")) {
                    ForEach(Self.groups, id: \.title) { group in
                        SettingsRow(group.title)
                        ForEach(group.kinds, id: \.self) { kind in
                            SettingsDivider()
                            SettingsToggleRow(
                                kind.settingsTitle, caption: kind.settingsCaption,
                                isOn: allows(kind), systemImage: kind.settingsSymbol
                            )
                        }
                    }
                }
                widgets
                appearance
                IslandSettingsPreview(settings: settings)
                SettingsGroup(loc("Advanced")) {
                    DisclosureGroup(loc("Event priority and duration"), isExpanded: $showsAdvanced) {
                        IslandEventSettings(settings: $settings)
                    }
                    .padding(.vertical, 10)
                    SettingsDivider()
                    DisclosureGroup(loc("Sources and quiet apps"), isExpanded: $showsSources) {
                        IslandSourceSettings(
                            settings: $settings, calendars: calendars, calendarAccess: calendarAccess,
                            places: places, devices: devices
                        )
                    }
                    .padding(.vertical, 10)
                }
                stores
            }
            .disabled(!settings.isEnabled)
            SettingsGroup(loc("Reset")) {
                SettingsRow(loc("Island settings")) {
                    Button(loc("Restore defaults")) { settings = IslandSettings() }
                        .buttonStyle(.bordered)
                }
            }
        }
    }

    private var widgets: some View {
        SettingsGroup(loc("Widgets when opened")) {
            SettingsRow(
                loc("Mini widgets"),
                caption: loc("Shown when no event is available. Use the arrows to change their order.")
            )
            KeyboardNavigationRows(settings.miniWidgets.shown + settings.miniWidgets.hidden) { widget in
                SettingsDivider()
                SettingsRow(widget.title, systemImage: widget.settingsSymbol) {
                    HStack(spacing: 8) {
                        if let index = settings.miniWidgets.shown.firstIndex(of: widget) {
                            moveButton(widget, by: -1, disabled: index == 0)
                            moveButton(widget, by: 1, disabled: index == settings.miniWidgets.shown.count - 1)
                        }
                        SetupSwitch(isOn: shows(widget))
                    }
                }
            }
        }
    }

    private var appearance: some View {
        SettingsGroup(loc("Appearance")) {
            SettingsToggleRow(loc("Show labels in the compact island"), isOn: $settings.showsCompactLabels)
            SettingsDivider()
            DisclosureGroup(loc("Events in the compact island"), isExpanded: $showsCompactChoices) {
                ForEach(Self.eventKinds, id: \.self) { kind in
                    SettingsDivider()
                    SettingsToggleRow(kind.settingsTitle, isOn: Binding(
                        get: { settings.compactMutedEvents.allows(kind) },
                        set: { settings.compactMutedEvents.set(kind, allowed: $0) }
                    ), systemImage: kind.settingsSymbol)
                        .disabled(!settings.mutedEvents.allows(kind))
                }
            }
            .padding(.vertical, 10)
            SettingsDivider()
            SettingsRow(
                loc("Motion"),
                caption: loc("Follows Reduce Motion in macOS Accessibility settings")
            )
        }
    }

    private var stores: some View {
        SettingsGroup(loc("Stores")) {
            SettingsToggleRow(
                loc("Put files dropped on the notch on the Shelf"),
                caption: shelfIsOn ? loc("Drag files to the notch to keep them at hand")
                    : loc("Turn on the Shelf module to use this"),
                isOn: Binding(
                    get: { shelfIsOn && settings.dropsOnShelf },
                    set: { settings.dropsOnShelf = $0 }
                ), systemImage: "tray.and.arrow.down"
            )
            .disabled(!shelfIsOn)
            SettingsDivider()
            SettingsRow(
                loc("Event history"),
                caption: loc("Kept only while on the island. Dismissed and snoozed events are forgotten on quit."),
                systemImage: "clock.arrow.circlepath"
            ) {
                Text(loc("Not kept")).font(.system(size: 12)).foregroundStyle(PageStyle.value)
            }
        }
    }

    private func moveButton(_ widget: IslandMiniWidget, by step: Int, disabled: Bool) -> some View {
        Button { settings.miniWidgets.move(widget, by: step) } label: {
            Image(systemName: step < 0 ? "arrow.up" : "arrow.down")
        }
        .buttonStyle(.borderless)
        .disabled(disabled)
        .accessibilityLabel(step < 0 ? loc("Move up") : loc("Move down"))
        .help(step < 0 ? loc("Move up") : loc("Move down"))
    }

    private func allows(_ kind: IslandEventKind) -> Binding<Bool> {
        Binding(
            get: { settings.mutedEvents.allows(kind) },
            set: { settings.mutedEvents.set(kind, allowed: $0) }
        )
    }

    private func shows(_ widget: IslandMiniWidget) -> Binding<Bool> {
        Binding(
            get: { settings.miniWidgets.contains(widget) },
            set: { isOn in
                if isOn != settings.miniWidgets.contains(widget) { settings.miniWidgets.toggle(widget) }
            }
        )
    }
}

extension IslandEventKind {
    var settingsTitle: String {
        switch self {
        case .meeting: loc("Meeting starts soon")
        case .inProgress: loc("Meeting in progress")
        case .timers: loc("Timers")
        case .systemAlert: loc("System alerts")
        case .network: loc("Network")
        case .build: loc("Builds")
        case .devServers: loc("Dev servers and containers")
        case .charging: loc("Charging")
        case .keepAwake: loc("Keep Awake")
        case .focus: loc("Focus")
        case .nowPlaying: loc("Now Playing")
        case .weather: loc("Rain")
        case .copied: loc("Copied")
        case .shelfDrop: loc("Files dropped on the notch")
        case .downloads: loc("Downloads")
        case .airPods: loc("AirPods and headphones")
        case .volume: loc("Volume and brightness")
        // Reserved: nothing produces it yet, so the page has no switch for it.
        case .agents: ""
        }
    }

    var settingsCaption: String {
        switch self {
        case .meeting: loc("Before an event in your selected calendars")
        case .inProgress: loc("The time left until it ends")
        case .timers: loc("While a timer runs")
        case .systemAlert: loc("A hot CPU or a startup disk running out of space")
        case .network: loc("Wi-Fi lost, VPN off, ping back to normal, traffic paused")
        case .build: loc("Xcode builds running and finished")
        case .devServers: loc("A new local server, a container that stopped")
        case .charging: loc("When the power cable goes in")
        case .keepAwake: loc("While GlassWork keeps the Mac awake")
        case .focus: loc("A Focus turning on or off")
        case .nowPlaying: loc("While music plays; needs the Now Playing module or its widget")
        case .weather: loc("Rain coming at the first Weather place")
        case .copied: loc("Each time you copy something")
        case .shelfDrop: loc("How many files went onto the Shelf")
        case .downloads: loc("Files downloading to the Downloads folder")
        case .airPods: loc("The sound moving to them, with their batteries")
        case .volume: loc("When you change them")
        case .agents: ""
        }
    }

    var settingsSymbol: String {
        switch self {
        case .meeting: "calendar.badge.clock"
        case .inProgress: "calendar"
        case .timers: "timer"
        case .systemAlert: "exclamationmark.triangle"
        case .network: "wifi"
        case .build: "hammer"
        case .devServers: "server.rack"
        case .charging: "bolt"
        case .keepAwake: "cup.and.saucer"
        case .focus: "moon"
        case .nowPlaying: "music.note"
        case .weather: "cloud.rain"
        case .copied: "doc.on.clipboard"
        case .shelfDrop: "tray.and.arrow.down"
        case .downloads: "arrow.down.circle"
        case .airPods: "headphones"
        case .volume: "speaker.wave.2"
        case .agents: "terminal"
        }
    }
}

extension IslandMiniWidget {
    var settingsSymbol: String {
        switch self {
        case .upNext: "calendar"
        case .weather: "cloud.sun"
        case .rates: "chart.line.uptrend.xyaxis"
        case .cpu: "cpu"
        case .memory: "memorychip"
        case .battery: "battery.75percent"
        }
    }
}
