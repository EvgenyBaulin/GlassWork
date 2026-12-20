import GlassWorkCore
import SwiftUI

/// Behaviour: when the Dock hides, what it shows, and what happens to the system Dock.
struct DockBehaviourView: View {
    let store: SettingsStore

    private var dock: DockSettings {
        store.settings.dock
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
                DockSettingRow(title: loc("Open animation")) {
                    Text(loc("Bounce")).foregroundStyle(.secondary)
                }
                DockSettingRow(title: loc("Minimize effect")) {
                    Text(loc("Genie")).foregroundStyle(.secondary)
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
