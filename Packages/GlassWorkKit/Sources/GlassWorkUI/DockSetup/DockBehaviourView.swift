import GlassWorkCore
import SwiftUI

/// Behaviour: when the Dock hides, what it shows, and what happens to the system Dock.
struct DockBehaviourView: View {
    let store: SettingsStore
    /// Fixed values for snapshots; the Mac's own otherwise.
    var system = DockSystemOptions.current

    private var dock: DockSettings {
        store.settings.dock
    }

    private static func title(_ effect: DockSystemOptions.MinimizeEffect) -> String {
        switch effect {
        case .genie: loc("Genie")
        case .scale: loc("Minimize effect scale")
        case .suck: loc("Minimize effect suck")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            DockHeading(loc("Showing and hiding"))
            VStack(spacing: 0) {
                DockSettingRow(
                    title: loc("Hide automatically"),
                    note: loc("Comes back when the pointer reaches the edge")
                ) {
                    SetupSwitch(isOn: flag(\.autoHides))
                }
                DockSettingRow(title: loc("Open animation"), note: loc("Follows the macOS setting")) {
                    Text(system.animatesLaunches ? loc("Bounce") : loc("Off")).foregroundStyle(.secondary)
                }
                DockSettingRow(title: loc("Minimize effect"), note: loc("Follows the macOS setting")) {
                    Text(Self.title(system.effect)).foregroundStyle(.secondary)
                }
            }
            .dockSettingsCard()
            DockHeading(loc("What the Dock shows"))
            VStack(spacing: 0) {
                DockSettingRow(title: loc("Dots under open apps")) {
                    SetupSwitch(isOn: flag(\.showsRunningIndicators))
                }
                DockSettingRow(title: loc("Recent apps")) {
                    SetupSwitch(isOn: flag(\.showsRecents))
                }
                DockSettingRow(
                    title: loc("Drag the newest file from the Downloads tile"),
                    note: loc("Drag the tile into any app to hand over the latest download")
                ) {
                    SetupSwitch(isOn: flag(\.dragsNewestDownload))
                }
            }
            .dockSettingsCard()
            DockHeading(loc("Shared card actions"))
            VStack(spacing: 0) {
                DockSettingRow(title: loc("Open card on click"), note: loc("Instead of the quick action")) {
                    SetupSwitch(isOn: Binding(
                        get: { dock.sharedCardActions.opensCardOnClick },
                        set: { value in store.update { $0.dock.sharedCardActions.opensCardOnClick = value } }
                    ))
                }
                DockSettingRow(title: loc("Quick-start timer")) {
                    TimerMinutesStepper(minutes: Binding(
                        get: { dock.sharedCardActions.timerMinutes },
                        set: { value in store.update { $0.dock.sharedCardActions.timerMinutes = value } }
                    ))
                }
            }
            .dockSettingsCard()
            DockHeading(loc("macOS Dock"))
            DockSettingRow(
                title: loc("Bring it back if GlassWork stops"),
                note: loc("A small watchdog restores it after a crash")
            ) {
                Text(loc("Always on"))
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Color.primary.opacity(0.6))
            }
            .dockSettingsCard()
        }
    }

    private func flag(_ path: WritableKeyPath<DockSettings, Bool>) -> Binding<Bool> {
        Binding(
            get: { dock[keyPath: path] },
            set: { value in store.update { $0.dock[keyPath: path] = value } }
        )
    }
}
