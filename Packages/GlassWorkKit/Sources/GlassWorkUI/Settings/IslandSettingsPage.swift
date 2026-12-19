import GlassWorkCore
import SwiftUI

/// The Island settings page: whether it is on, what it reacts to, what it shows and what it keeps.
public struct IslandSettingsContent: View {
    @Binding private var settings: IslandSettings
    /// The Shelf module is on: only then can files dropped on the notch go there.
    private let shelfIsOn: Bool

    public init(settings: Binding<IslandSettings>, shelfIsOn: Bool) {
        _settings = settings
        self.shelfIsOn = shelfIsOn
    }

    /// The kinds in the order the page lists them. `.agents` has no events yet, so it has no switch.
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

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsGroup(loc("Island")) {
                SettingsToggleRow(
                    loc("Island"),
                    caption: loc("Shows what is happening around the camera notch"),
                    isOn: $settings.isEnabled
                )
            }
            Group {
                ForEach(Self.groups, id: \.title) { group in
                    SettingsGroup(group.title) {
                        ForEach(Array(group.kinds.enumerated()), id: \.element) { index, kind in
                            if index > 0 {
                                SettingsDivider()
                            }
                            SettingsToggleRow(
                                kind.settingsTitle,
                                caption: kind.settingsCaption,
                                isOn: allows(kind),
                                systemImage: kind.settingsSymbol
                            )
                        }
                    }
                }
                shows
                stores
            }
            .disabled(!settings.isEnabled)
        }
    }

    private var shows: some View {
        SettingsGroup(loc("Shows")) {
            SettingsToggleRow(
                loc("Open the island on hover"),
                caption: loc("Otherwise it opens on a click"),
                isOn: $settings.expandsOnHover,
                systemImage: "cursorarrow.rays"
            )
            SettingsDivider()
            SettingsRow(
                loc("Time on screen"),
                caption: loc(
                    "For events that pass, such as a copy or a volume change: \(Int(IslandEventDuration.short.seconds)), \(Int(IslandEventDuration.normal.seconds)) or \(Int(IslandEventDuration.long.seconds)) seconds"
                ),
                systemImage: "clock"
            ) {
                SettingsSegmented([
                    (IslandEventDuration.short, loc("Short")),
                    (IslandEventDuration.normal, loc("Medium")),
                    (IslandEventDuration.long, loc("Long")),
                ], selection: $settings.eventDuration)
            }
            SettingsDivider()
            SettingsRow(
                loc("Widgets when opened"),
                caption: loc("Shown when you open the island with nothing happening. Reorder them on the island.")
            )
            KeyboardNavigationRows(widgetOrder) { widget in
                SettingsDivider()
                SettingsToggleRow(widget.title, isOn: shows(widget), systemImage: widget.settingsSymbol)
            }
        }
    }

    private var stores: some View {
        SettingsGroup(loc("Stores")) {
            SettingsToggleRow(
                loc("Put files dropped on the notch on the Shelf"),
                caption: shelfIsOn
                    ? loc("Drag files to the notch to keep them at hand")
                    : loc("Turn on the Shelf module to use this"),
                isOn: Binding(
                    get: { shelfIsOn && settings.dropsOnShelf },
                    set: { settings.dropsOnShelf = $0 }
                ),
                systemImage: "tray.and.arrow.down"
            )
            .disabled(!shelfIsOn)
            SettingsDivider()
            SettingsRow(
                loc("Event history"),
                caption: loc("Kept only while on the island. Dismissed and snoozed events are forgotten on quit."),
                systemImage: "clock.arrow.circlepath"
            ) {
                Text(loc("Not kept"))
                    .font(.system(size: 12))
                    .foregroundStyle(PageStyle.value)
            }
        }
    }

    /// The chosen widgets in their order, then the others.
    private var widgetOrder: [IslandMiniWidget] {
        settings.miniWidgets.shown + settings.miniWidgets.hidden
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
                if isOn != settings.miniWidgets.contains(widget) {
                    settings.miniWidgets.toggle(widget)
                }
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
        case .meeting: loc("Five minutes before an event in your calendars")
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
