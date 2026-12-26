import GlassWorkCore
import SwiftUI

/// Card actions are local; feature data and appearance use the same settings on every surface.
public struct DockCardSettings: View {
    let module: ModuleID
    let store: SettingsStore
    let monitor: SystemMonitor
    var close: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.panelActions) private var actions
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
                ), sharedActions: store.settings.dock.sharedCardActions, openFeature: openFeature)
            }
            HStack {
                Spacer()
                Button(loc("Done"), action: finish).keyboardShortcut(.defaultAction)
            }.padding(12)
        }
        .frame(width: 720, height: 640)
        .sheet(isPresented: $showsFeature) {
            SharedDataSettings(
                module: module, store: store, agenda: monitor.agenda, rates: monitor.rates,
                weather: monitor.weather, everyday: monitor.everyday, netGuard: monitor.netGuard,
                player: monitor.nowPlaying,
                // The hardware kinds bring the sensor and accessory lists the pickers offer.
                snapshot: monitor.widgetSnapshot(for: [
                    .git, .containers, .devServers, .github, .temperature, .devices,
                ])
            )
            .task {
                // The devices are otherwise read only while their tile is wanted.
                if module == .simulators { await monitor.simulators.refresh() }
            }
        }
    }

    /// The feature's settings: here when they have a sheet, otherwise on their page of the main window. A card
    /// with no page keeps its choices inside the card.
    private var openFeature: (() -> Void)? {
        // A build without the filter has no protection section to show.
        if SharedDataSettings.modules.contains(module), module != .vpn || monitor.netGuard != nil {
            return { showsFeature = true }
        }
        guard !module.isDockOnly || [.endpoints, .photoFrame].contains(module) else { return nil }
        return {
            finish()
            actions.openSettings(module)
        }
    }

    private func finish() {
        if let close {
            close()
        } else {
            dismiss()
        }
    }
}

struct DockCardSettingsContent: View {
    let module: ModuleID
    @Binding var options: DockCardOptions
    var sharedActions = DockCardOptions()
    var openFeature: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsGroup(loc("Card actions")) {
                if module.hasQuickDockAction {
                    SettingsToggleRow(loc("Use shared card actions"), isOn: Binding(
                        get: { options.usesSharedSettings },
                        set: { options.setUsesSharedSettings($0, shared: sharedActions) }
                    ))
                    SettingsToggleRow(loc("Open card on click"), isOn: Binding(
                        get: { effective.opensCardOnClick },
                        set: { options.opensCardOnClick = $0 }
                    ))
                    .disabled(options.usesSharedSettings)
                }
                if module == .timers {
                    SettingsRow(loc("Quick-start timer")) {
                        TimerMinutesStepper(minutes: Binding(
                            get: { effective.timerMinutes },
                            set: { options.timerMinutes = $0 }
                        ))
                    }
                    .disabled(options.usesSharedSettings)
                }
                SettingsRow(
                    module.dockClickTitle(effective),
                    caption: module.hasDockCard && module.dockClickTitle(effective) != loc("Click: open card")
                        ? loc("Holding the tile opens its card.") : nil
                )
            }
            SettingsGroup(loc("Source")) {
                SettingsRow(
                    loc("Shared feature settings"),
                    caption: openFeature == nil
                        ? loc("This card keeps its own choices inside the card.")
                        : loc("Data and appearance are shared with the menu bar, panels and widgets.")
                ) {
                    if let openFeature { Button(loc("Customize…"), action: openFeature) }
                }
            }
        }
    }

    private var effective: DockCardOptions {
        options.usesSharedSettings ? sharedActions : options
    }
}

struct TimerMinutesStepper: View {
    @Binding var minutes: Int

    var body: some View {
        Stepper(value: $minutes, in: DockCardOptions.timerMinutesRange) {
            Text(loc("\(minutes) min"))
        }
        .fixedSize()
    }
}
