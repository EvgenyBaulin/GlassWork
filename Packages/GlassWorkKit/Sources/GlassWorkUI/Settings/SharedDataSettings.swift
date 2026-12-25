import GlassWorkCore
import SwiftUI

/// One settings sheet for module options, gallery details and Dock cards.
struct SharedDataSettings: View {
    /// The features this sheet has a section for.
    static let modules: Set<ModuleID> = HardwareDisplayOptions.modules.union([
        .calendar, .endsIn, .rates, .todos, .weather, .worldClocks, .nowPlaying, .clipboard, .keepAwake, .aiUsage,
        .git, .docker, .devServers, .github, .simulators, .updates, .vpn,
    ])

    let module: ModuleID
    let store: SettingsStore
    let agenda: AgendaStore?
    let rates: RatesStore?
    var weather: WeatherStore?
    var everyday: EverydayStore?
    var netGuard: NetGuardController?
    var player: NowPlayingStore?
    var snapshot: WidgetSnapshot?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            SettingsPageScroll {
                Text(module.title).font(.title2.weight(.semibold))
                if module == .updates {
                    UpdatesSettingsContent(settings: Binding(
                        get: { store.settings.updates },
                        set: { value in store.update { $0.updates = value } }
                    ))
                } else if module == .vpn, let netGuard {
                    NetGuardSettingsSection(controller: netGuard)
                } else if HardwareDisplayOptions.modules.contains(module) {
                    HardwareSettingsSection(
                        module: module,
                        store: store,
                        sensors: snapshot?.instanceData?.hardware?.sensors ?? snapshot?.sensors,
                        devices: snapshot?.instanceData?.hardware?.devices ?? snapshot?.devices ?? [],
                        layout: .cards
                    )
                } else if module == .aiUsage {
                    AIUsageSettingsSection(store: store, reading: snapshot?.aiUsage)
                } else if DeveloperSettingsSection.modules.contains(module) {
                    DeveloperSettingsSection(module: module, store: store, snapshot: snapshot)
                } else if module == .rates {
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
