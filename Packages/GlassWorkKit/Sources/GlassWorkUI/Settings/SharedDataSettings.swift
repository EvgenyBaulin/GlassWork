import GlassWorkCore
import SwiftUI

/// One settings sheet for module options, gallery details and Dock cards.
struct SharedDataSettings: View {
    let module: ModuleID
    let store: SettingsStore
    let agenda: AgendaStore?
    let rates: RatesStore?
    var snapshot: WidgetSnapshot?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            SettingsPageScroll {
                Text(module.title).font(.title2.weight(.semibold))
                if HardwareDisplayOptions.modules.contains(module) {
                    HardwareSettingsSection(
                        module: module,
                        store: store,
                        sensors: snapshot?.instanceData?.hardware?.sensors ?? snapshot?.sensors,
                        devices: snapshot?.instanceData?.hardware?.devices ?? snapshot?.devices ?? []
                    )
                } else if module == .rates {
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
