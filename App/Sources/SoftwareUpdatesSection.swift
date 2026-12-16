import GlassWorkUI
import SwiftUI

struct SoftwareUpdatesSection: View {
    @Bindable var updates: UpdateController

    var body: some View {
        SettingsGroup(loc("Software Updates")) {
            if updates.usesLocalBuild {
                SettingsRow(loc("Updates are installed by the local build")) { EmptyView() }
            } else {
                SettingsToggleRow(
                    loc("Check for updates automatically"),
                    caption: updates.isAvailable ? nil : loc("Updates are unavailable"),
                    isOn: $updates.automaticallyChecks
                )
                .disabled(!updates.isAvailable)
                SettingsDivider()
                SettingsRow(loc("Last update check")) {
                    Group {
                        if let date = updates.lastCheckDate {
                            Text(date, format: .dateTime.year().month().day().hour().minute())
                        } else {
                            Text(loc("Never"))
                        }
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                }
                SettingsDivider()
                SettingsButtonRow {
                    SettingsButton(loc("Check Now")) { updates.checkNow() }
                        .disabled(!updates.canCheck)
                }
            }
        }
    }
}
