import GlassWorkCore
import SwiftUI

/// The Menu Bar section of the main window: Items or Options, switched from the window's header.
public struct MenuBarSetupSection: View {
    private let store: SettingsStore
    private let monitor: SystemMonitor
    private let now: Date?
    private let openOptions: (ModuleID) -> Void
    private let openShortcuts: () -> Void
    private let openMore: () -> Void
    private let didMove: (String) -> Void
    @State private var tab = MenuBarTab.items
    @State private var selection: ModuleID?

    public init(
        store: SettingsStore,
        monitor: SystemMonitor,
        now: Date? = nil,
        openOptions: @escaping (ModuleID) -> Void,
        openShortcuts: @escaping () -> Void,
        openMore: @escaping () -> Void,
        didMove: @escaping (String) -> Void
    ) {
        self.store = store
        self.monitor = monitor
        self.now = now
        self.openOptions = openOptions
        self.openShortcuts = openShortcuts
        self.openMore = openMore
        self.didMove = didMove
    }

    public var body: some View {
        Group {
            switch tab {
            case .items:
                MenuBarSetupView(
                    store: store,
                    monitor: monitor,
                    selection: $selection,
                    now: now,
                    openOptions: openOptions,
                    didMove: didMove
                )
            case .options:
                MenuBarOptionsView(
                    store: store, monitor: monitor, now: now,
                    openShortcuts: openShortcuts, openMore: openMore
                )
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .padding(.bottom, 16)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                MenuBarTabs(selection: $tab)
            }
        }
    }
}
