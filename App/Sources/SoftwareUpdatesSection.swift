import GlassWorkUI
import SwiftUI

struct SoftwareUpdatesSection: View {
    @Bindable var updates: UpdateController

    var body: some View {
        if !updates.usesLocalBuild {
            SettingsToggleRow(
                loc("Check for updates automatically"),
                caption: updates.isAvailable
                    ? loc("New versions come from GitHub. GlassWork checks once a day and asks before installing.")
                    : loc("Updates are unavailable"),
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
                SettingsButton(loc("Check for Updates…")) { updates.checkNow() }
                    .disabled(!updates.canCheck)
            }
        }
    }
}
