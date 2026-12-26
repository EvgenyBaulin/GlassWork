import SwiftUI

/// The switch of the beta hiding feature, with what it does: on the Options and Hidden Bar tabs.
struct HidingSwitchCard: View {
    @Binding var isOn: Bool

    var body: some View {
        LabeledContent {
            SetupSwitch(isOn: $isOn)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(loc("Hide icons")).font(.system(size: 12.5, weight: .medium))
                    BetaBadge()
                }
                Text(loc("Tucks extra icons out of the menu bar; click ‹ to see them. Still in the works and may lag."))
                    .font(.system(size: 11))
                    .foregroundStyle(SetupStyle.note)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .labeledContentStyle(SetupLabeledContentStyle())
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .setupCard()
    }
}
