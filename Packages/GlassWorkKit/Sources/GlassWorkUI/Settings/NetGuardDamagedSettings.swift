import SwiftUI

/// Shown instead of the protection settings while their file cannot be trusted: traffic stays paused until the
/// file is fixed or the user confirms a reset.
struct NetGuardDamagedSettings: View {
    let reset: () -> Void
    @State private var confirms = false

    var body: some View {
        SettingsGroup(loc("Damaged settings file")) {
            SettingsRow(
                loc("The protection settings file can’t be read"),
                caption: loc(
                    """
                    Traffic stays paused. Fix netguard.json and reopen GlassWork, or reset the protection settings.
                    """
                ),
                systemImage: "exclamationmark.triangle.fill",
                imageTint: Palette.orange
            )
            SettingsDivider()
            SettingsRow(loc("Reset protection settings")) {
                SettingsButton(loc("Reset…")) { confirms = true }
            }
        }
        .confirmationDialog(loc("Reset protection settings?"), isPresented: $confirms) {
            Button(loc("Reset"), role: .destructive, action: reset)
            Button(loc("Cancel"), role: .cancel) {}
        } message: {
            Text(loc("Allowed countries and rules are erased. Protection stays off until you add a country."))
        }
    }
}
