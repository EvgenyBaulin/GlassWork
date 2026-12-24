import GlassWorkCore
import SwiftUI

/// Card actions are local; feature data and appearance use the same settings on every surface.
public struct DockCardSettings: View {
    let module: ModuleID
    let store: SettingsStore
    let monitor: SystemMonitor
    var close: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @State private var showsFeature = false

    public init(module: ModuleID, store: SettingsStore, monitor: SystemMonitor, close: (() -> Void)? = nil) {
        self.module = module
        self.store = store
        self.monitor = monitor
        self.close = close
    }

    public var body: some View {
        VStack(spacing: 0) {
            SettingsPageScroll {
                Text(module.title).font(.title2.weight(.semibold))
                DockCardSettingsContent(module: module, options: Binding(
                    get: { store.settings.dock.cardOptions[module.rawValue] ?? DockCardOptions() },
                    set: { value in store.update { $0.dock.cardOptions[module.rawValue] = value } }
                ), sharedActions: store.settings.dock.sharedCardActions, openFeature: { showsFeature = true })
            }
            HStack {
                Spacer()
                Button(loc("Done")) { if let close { close() } else { dismiss() } }.keyboardShortcut(.defaultAction)
            }.padding(12)
        }
        .frame(width: 720, height: 640)
        .sheet(isPresented: $showsFeature) {
            SharedDataSettings(
                module: module, store: store, agenda: monitor.agenda, rates: monitor.rates,
                weather: monitor.weather, everyday: monitor.everyday, player: monitor.nowPlaying, monitor: monitor
            )
        }
    }
}

struct DockCardSettingsContent: View {
    let module: ModuleID
    @Binding var options: DockCardOptions
    var sharedActions = DockCardOptions()
    var openFeature: (() -> Void)?
    @State var showsAdvanced = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsGroup(loc("What to show")) {
                SettingsToggleRow(loc("Use shared card actions"), isOn: $options.usesSharedSettings)
                SettingsRow(
                    options.usesSharedSettings ? loc("Shared card actions") : loc("Actions for this Dock card"),
                    caption: loc("Holding the tile opens its card. Feature data always uses shared settings.")
                )
            }
            SettingsGroup(loc("Data")) {
                SettingsRow(
                    loc("Shared feature settings"),
                    caption: loc("Data and appearance are shared with the menu bar, panels and widgets.")
                ) {
                    if let openFeature { Button(loc("Customize…"), action: openFeature) }
                }
            }
            SettingsGroup(loc("Appearance")) {
                SettingsRow(loc("Preview")) {
                    Text(
                        (options.usesSharedSettings ? sharedActions : options)
                            .opensCardOnClick ? loc("Open Card") : module.dockClickTitle
                    )
                    .foregroundStyle(.secondary)
                }
            }
            SettingsGroup(loc("Advanced")) {
                DisclosureGroup(loc("Card actions"), isExpanded: $showsAdvanced) {
                    if module.hasDockCard {
                        SettingsToggleRow(loc("Open card on click"), isOn: Binding(
                            get: { effectiveActions.opensCardOnClick },
                            set: { options.opensCardOnClick = $0 }
                        ))
                        .disabled(options.usesSharedSettings)
                    }
                    if module == .timers {
                        SettingsRow(loc("Quick-start timer")) {
                            Stepper(value: Binding(
                                get: { effectiveActions.timerMinutes },
                                set: { options.timerMinutes = $0 }
                            ), in: 1 ... 1440) {
                                Text(loc("\(effectiveActions.timerMinutes) min"))
                            }
                        }.disabled(options.usesSharedSettings)
                    }
                    Button(loc("Use shared settings")) { options = DockCardOptions() }
                }
            }
        }
    }

    private var effectiveActions: DockCardOptions {
        options.usesSharedSettings ? sharedActions : options.resolved
    }
}

struct DockSharedActionsSettings: View {
    @Binding var actions: DockCardOptions

    var body: some View {
        SettingsGroup(loc("Shared card actions")) {
            SettingsToggleRow(loc("Open card on click"), isOn: $actions.opensCardOnClick)
            SettingsRow(loc("Quick-start timer")) {
                Stepper(value: $actions.timerMinutes, in: 1 ... 1440) {
                    Text(loc("\(actions.timerMinutes) min"))
                }
            }
        }
    }
}
