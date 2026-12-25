import GlassWorkCore
import SwiftUI

/// The Dock section of the main window: Appearance, Items or Behaviour, switched from the window's header. What the
/// design has no place for (presets by hand, schedule, the system Dock's saved settings) is behind "Dock Options…".
public struct DockSetupSection<Options: View>: View {
    private let store: SettingsStore
    private let monitor: SystemMonitor
    private let options: () -> Options
    @State private var tab = DockTab.appearance
    @State private var showsOptions = false

    /// - Parameter options: The other Dock settings, shown in a sheet.
    public init(
        store: SettingsStore,
        monitor: SystemMonitor,
        @ViewBuilder options: @escaping () -> Options
    ) {
        self.store = store
        self.monitor = monitor
        self.options = options
    }

    public var body: some View {
        ScrollView {
            DockSetupView(store: store, monitor: monitor, tab: tab)
                .padding(.horizontal, 24)
                .padding(.top, 12)
                .padding(.bottom, 16)
        }
        .mainHeaderAccessory {
            HStack(spacing: 8) {
                Button(loc("Dock Options…")) { showsOptions = true }
                SetupSegments(options: DockTab.allCases, selection: $tab, label: loc("Dock"), title: \.title)
            }
        }
        .sheet(isPresented: $showsOptions) {
            VStack(spacing: 0) {
                options()
                HStack {
                    Spacer()
                    Button(loc("Done")) { showsOptions = false }.keyboardShortcut(.defaultAction)
                }
                .padding(12)
            }
            .frame(width: 560, height: 560)
        }
    }
}

/// What sits under the header: the live Dock, the switch, and the tab chosen.
struct DockSetupView: View {
    let store: SettingsStore
    let monitor: SystemMonitor
    let tab: DockTab
    /// Fixed values for snapshots; the Mac's own otherwise.
    var system = DockSystemOptions.current
    @State private var isExplaining = false

    private var dock: DockSettings {
        store.settings.dock
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            DockLivePreview(settings: dock, monitor: monitor)
            onOrOff
            switch tab {
            case .appearance: DockAppearanceView(store: store)
            case .items: DockItemsView(store: store, monitor: monitor)
            case .behaviour: DockBehaviourView(store: store, system: system)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .sheet(isPresented: $isExplaining) {
            DockFirstRunView(
                presets: DockPresets.offered(in: dock),
                proceed: {
                    isExplaining = false
                    enable()
                },
                applyPreset: { preset in
                    store.update { DockPresets.apply(preset, current: nil, to: &$0.dock) }
                },
                cancel: { isExplaining = false }
            )
        }
    }

    private var onOrOff: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(dock.isEnabled ? loc("GlassWork Dock is on") : loc("GlassWork Dock is off"))
                    .font(.system(size: 13, weight: .semibold))
                Text(dock.isEnabled ? Self.onText : Self.offText)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.primary.opacity(0.65))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityHidden(true)
            Spacer(minLength: 0)
            SetupSwitch(isOn: Binding(
                get: { dock.isEnabled },
                set: { value in
                    if !value {
                        store.update { $0.dock.isEnabled = false }
                    } else if dock.hasSeenIntro {
                        enable()
                    } else {
                        isExplaining = true
                    }
                }
            ))
            .accessibilityLabel(dock.isEnabled ? loc("GlassWork Dock is on") : loc("GlassWork Dock is off"))
            .accessibilityHint(dock.isEnabled ? Self.onText : Self.offText)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(minHeight: 60)
        .frame(maxWidth: .infinity, alignment: .leading)
        .setupCard()
    }

    private static var onText: String {
        loc("""
        The macOS Dock is hidden while this one runs. \
        It comes back as it was when you turn this off, quit GlassWork, or if GlassWork crashes.
        """)
    }

    private static var offText: String {
        loc("""
        The macOS Dock works as usual. \
        Turn this on and it hides until you turn this off, quit GlassWork, or GlassWork crashes.
        """)
    }

    private func enable() {
        store.update { $0.dock.enable(importing: SystemDockApps.read) }
    }
}
