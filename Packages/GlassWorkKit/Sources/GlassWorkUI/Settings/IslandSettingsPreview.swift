import GlassWorkCore
import IOKit.ps
import SwiftUI

/// A local demonstration using the same builder, queue and surface as the live island.
struct IslandSettingsPreview: View {
    let settings: IslandSettings
    @State private var kind = IslandEventKind.timers
    @State private var expanded = false
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    var body: some View {
        SettingsGroup(loc("Preview")) {
            SettingsRow(loc("Sample event")) {
                Picker(loc("Sample event"), selection: $kind) {
                    ForEach([IslandEventKind.meeting, .timers, .nowPlaying, .charging], id: \.self) { kind in
                        Text(kind.settingsTitle).tag(kind)
                    }
                }
                .labelsHidden()
                .fixedSize()
            }
            SettingsDivider()
            SettingsToggleRow(loc("Expanded preview"), isOn: $expanded)
            previewSurface
                .frame(maxWidth: .infinity, minHeight: expanded ? 240 : 65, alignment: .top)
                .allowsHitTesting(false)
                .clipped()
            SettingsRow(
                loc("Preview uses your event and appearance choices"),
                caption: loc("Sample data only; no event is sent to the island")
            )
        }
    }

    private var previewSurface: IslandView {
        var view = IslandView(store: previewStore(), geometry: Self.geometry, tracksHover: false)
        view.fixedNow = now
        return view
    }

    private func previewStore() -> IslandStore {
        let store = IslandStore()
        var choices = settings
        choices.automaticallyExpands = false
        store.apply(choices)
        var input = IslandInput()
        input.battery = battery(onAC: false)
        store.update(input: input, now: now)
        switch kind {
        case .meeting:
            input.calendarEvents = [AgendaEvent(
                id: "preview", title: loc("Meeting"), start: now.addingTimeInterval(240),
                end: now.addingTimeInterval(2040)
            )]
        case .nowPlaying:
            input.nowPlaying = NowPlayingSession(
                track: NowPlayingTrack(title: loc("Now Playing")), isPlaying: true
            )
        case .charging:
            input.battery = battery(onAC: true)
        default:
            input.timers = [CountdownTimer(title: loc("Timer"), duration: 300, start: now)]
        }
        store.update(input: input, now: now)
        if expanded { store.lifecycle.openFromKeyboard() }
        return store
    }

    private func battery(onAC: Bool) -> BatterySample {
        BatteryReader.parse([
            kIOPSCurrentCapacityKey: 75, kIOPSMaxCapacityKey: 100,
            kIOPSIsChargingKey: onAC,
            kIOPSPowerSourceStateKey: onAC ? kIOPSACPowerValue : kIOPSBatteryPowerValue,
        ], smart: ["AdapterDetails": ["Watts": 67]])
    }

    private static var geometry: IslandGeometry {
        IslandGeometry(screen: IslandScreen(
            frame: CGRect(x: 0, y: 0, width: 1440, height: 900), safeAreaTop: 32,
            auxiliaryLeftWidth: 628, auxiliaryRightWidth: 628, menuBarHeight: 32
        ))
    }
}
