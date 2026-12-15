import GlassWorkUI
import SwiftUI

struct SoftwareUpdatesSection: View {
    @Bindable var updates: UpdateController

    var body: some View {
        Section(loc("Software Updates")) {
            if updates.usesLocalBuild {
                Text(loc("Updates are installed by the local build"))
                    .foregroundStyle(.secondary)
            } else {
                Toggle(loc("Check for updates automatically"), isOn: $updates.automaticallyChecks)
                    .disabled(!updates.isAvailable)
                LabeledContent(loc("Last update check")) {
                    if let date = updates.lastCheckDate {
                        Text(date, format: .dateTime.year().month().day().hour().minute())
                    } else {
                        Text(loc("Never"))
                    }
                }
                Button(loc("Check Now")) { updates.checkNow() }
                    .disabled(!updates.canCheck)
                if !updates.isAvailable {
                    Text(loc("Updates are unavailable"))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}
