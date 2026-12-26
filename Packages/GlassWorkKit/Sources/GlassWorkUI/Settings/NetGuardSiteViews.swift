import NetGuardCore
import SwiftUI

/// The added sites as a plain list, without the rule syntax they are stored in.
struct NetGuardSiteRows: View {
    let entries: [RuleEntry]
    let remove: (RuleEntry) -> Void

    var body: some View {
        if entries.isEmpty {
            Text(loc("No sites added yet."))
                .font(.system(size: 12))
                .foregroundStyle(PageStyle.caption)
        } else {
            VStack(spacing: 0) {
                ForEach(entries) { entry in
                    SettingsRow(NetGuardText.entry(entry.kind)) {
                        SettingsButton(loc("Remove")) { remove(entry) }
                    }
                    SettingsDivider()
                }
            }
        }
    }
}

/// Says why protection is off without a country, and that adding the first one turned it on.
struct NetGuardCountryNote: View {
    let hasCountries: Bool
    let turnedOn: Bool

    var body: some View {
        if !hasCountries {
            SettingsDivider()
            SettingsNote(loc("Protection is off. Add a country to turn it on."))
        } else if turnedOn {
            SettingsDivider()
            SettingsNote(loc("Protection is now on."))
        }
    }
}

extension NetGuardText {
    static func entry(_ kind: RuleEntry.Kind) -> String {
        switch kind {
        case let .site(name): name
        case let .list(name): loc("List “\(name)”")
        case let .containing(text): loc("Addresses containing “\(text)”")
        case .advanced: loc("Advanced rule")
        }
    }
}
