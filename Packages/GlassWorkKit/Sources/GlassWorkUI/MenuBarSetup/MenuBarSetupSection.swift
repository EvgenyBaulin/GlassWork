import AppKit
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
    private let isAllowedInMenuBar: () -> Bool
    private let openMenuBarSettings: () -> Void
    private let hiddenBar: HiddenBarModel
    @State private var isAllowed = true
    @State private var tab = MenuBarTab.items
    @State private var selection: ModuleID?

    public init(
        store: SettingsStore,
        monitor: SystemMonitor,
        now: Date? = nil,
        openOptions: @escaping (ModuleID) -> Void,
        openShortcuts: @escaping () -> Void,
        openMore: @escaping () -> Void,
        didMove: @escaping (String) -> Void,
        isAllowedInMenuBar: @escaping () -> Bool = { true },
        openMenuBarSettings: @escaping () -> Void = {},
        hiddenBar: HiddenBarModel? = nil
    ) {
        self.hiddenBar = hiddenBar ?? HiddenBarModel(hasAccessibility: false)
        self.isAllowedInMenuBar = isAllowedInMenuBar
        self.openMenuBarSettings = openMenuBarSettings
        self.store = store
        self.monitor = monitor
        self.now = now
        self.openOptions = openOptions
        self.openShortcuts = openShortcuts
        self.openMore = openMore
        self.didMove = didMove
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !isAllowed {
                // Off in System Settings, macOS hides every item of the app, the GlassWork icon included.
                PanelBanner(
                    symbol: "menubar.rectangle",
                    title: loc("macOS hides GlassWork in the menu bar"),
                    message: loc("Turn on GlassWork in System Settings → Menu Bar → Allow in the Menu Bar."),
                    actionTitle: loc("Open System Settings"),
                    action: openMenuBarSettings
                )
            }
            content
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .padding(.bottom, 16)
        .mainHeaderAccessory {
            MenuBarTabs(selection: $tab)
        }
        .task {
            isAllowed = isAllowedInMenuBar()
            showHiddenBarTabIfAsked()
        }
        .onChange(of: hiddenBar.wantsSettings) { showHiddenBarTabIfAsked() }
        .onChange(of: tab) { _, new in
            if new == .hiddenBar, store.settings.hiding.isEnabled {
                hiddenBar.actions.refresh()
            }
        }
        .onChange(of: store.settings.hiding.isEnabled) { _, isOn in
            guard isOn, tab == .hiddenBar else { return }
            Task {
                // The separators are added to the menu bar after the setting changes.
                try? await Task.sleep(for: .seconds(1))
                hiddenBar.actions.refresh()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            isAllowed = isAllowedInMenuBar()
        }
    }

    /// The Hidden Bar's settings button opens this tab.
    private func showHiddenBarTabIfAsked() {
        guard hiddenBar.wantsSettings else { return }
        hiddenBar.wantsSettings = false
        tab = .hiddenBar
    }

    @ViewBuilder
    private var content: some View {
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
        case .hiddenBar:
            HiddenBarListsView(model: hiddenBar, isHidingOn: Binding(
                get: { store.settings.hiding.isEnabled },
                set: { isOn in store.update { $0.hiding.isEnabled = isOn } }
            ))
        case .options:
            MenuBarOptionsView(
                store: store, monitor: monitor, now: now,
                openShortcuts: openShortcuts, openMore: openMore
            )
        }
    }
}
