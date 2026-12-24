import GlassWorkCore
import SwiftUI

/// Shared feature settings from the gallery and Dock.
struct SharedDataSettings: View {
    let module: ModuleID
    let store: SettingsStore
    let agenda: AgendaStore?
    let rates: RatesStore?
    var weather: WeatherStore?
    var everyday: EverydayStore?
    var player: NowPlayingStore?
    var monitor: SystemMonitor?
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
                } else if module == .weather {
                    WeatherSettingsSection(store: store, weather: weather)
                } else if module == .worldClocks {
                    WorldClockSettingsSection(store: store, everyday: everyday)
                } else if module == .nowPlaying {
                    NowPlayingSettingsSection(store: store, player: player)
                } else if module == .clipboard {
                    ClipboardSettingsSection(store: store)
                } else if module == .keepAwake, let everyday {
                    KeepAwakeSettingsSection(store: store, everyday: everyday)
                } else if module == .todos, let agenda {
                    TodoListSection(agenda: agenda, store: store)
                } else if [.calendar, .endsIn].contains(module), let agenda {
                    CalendarChoiceSection(agenda: agenda, store: store)
                } else if ModuleOptionSpec.rows(for: module).isEmpty, let monitor {
                    DockWidgetCard(module: module, monitor: monitor)
                } else if ModuleOptionSpec.rows(for: module).isEmpty {
                    SettingsGroup(loc("Data")) {
                        SettingsRow(loc("This feature uses shared data and has no additional display options."))
                    }
                } else {
                    Form { ModuleOptionRows(module: module, store: store) }
                        .formStyle(.grouped)
                        .frame(minHeight: 450)
                }
            }
            HStack {
                Spacer()
                Button(loc("Done")) { dismiss() }.keyboardShortcut(.defaultAction)
            }.padding(12)
        }.frame(width: 720, height: 640)
    }
}
