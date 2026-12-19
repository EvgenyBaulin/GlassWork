import GlassWorkCore
import SwiftUI

/// One settings sheet for every entry point into calendar and rates configuration.
struct SharedDataSettings: View {
    let module: ModuleID
    let store: SettingsStore
    let agenda: AgendaStore?
    let rates: RatesStore?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            SettingsPageScroll {
                Text(module.title).font(.title2.weight(.semibold))
                if module == .rates {
                    RatesSettingsContent(
                        settings: Binding(get: { store.settings.rates }, set: { value in
                            store.update { $0.rates = value }
                        }),
                        snapshot: rates?.snapshot ?? RatesSnapshot(),
                        failed: rates?.failedSources ?? []
                    )
                } else if let agenda {
                    CalendarChoiceSection(agenda: agenda, store: store)
                }
            }
            HStack {
                Spacer()
                Button(loc("Done")) { dismiss() }.keyboardShortcut(.defaultAction)
            }.padding(12)
        }.frame(width: 720, height: 640)
    }
}
