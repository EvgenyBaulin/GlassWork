import AppKit
import GlassWorkCore
import GlassWorkUI
import SwiftUI
import WidgetKit

/// The regular window behind the Dock icon. Closing it leaves the app running in the menu bar.
@MainActor
final class MainWindowController {
    private unowned let model: AppModel
    private let navigation = MainNavigation()
    private var window: NSWindow?
    private var observers: [any NSObjectProtocol] = []

    init(model: AppModel) {
        self.model = model
        navigation.onChange = { [weak self] in
            self?.refreshTitle()
            self?.reportVisibleSection()
        }
    }

    /// The window's title is set here, not by SwiftUI, so it is redrawn when the app's language changes.
    func relocalize() {
        refreshTitle()
    }

    private func refreshTitle() {
        window?.title = navigation.route.title
    }

    func show(_ section: MainSection) {
        navigation.go(to: MainRoute(section: section))
        show()
    }

    func show() {
        if window == nil {
            window = makeWindow()
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
        reportVisibleSection()
    }

    private func makeWindow() -> NSWindow {
        let view = MainWindowView(navigation: navigation) {
            MainWindowContent(route: $0, model: self.model, navigation: self.navigation)
        }
        .environment(\.panelActions, model.actions)
        .environment(\.settingsEditing, model.store.setEditing)
        .environment(\.fanControl, model.fans)
        .environment(\.chargeControl, model.charging)
        .environment(\.pasteAccess, .app)
        .appLocale()
        .tracksWindowVisibility()
        let hosting = NSHostingController(rootView: view)
        // AppKit owns the window size; live readings must not remeasure its content extrema.
        hosting.sizingOptions = []
        let created = NSWindow(contentViewController: hosting)
        // The page title; `navigationTitle` does not reach a window that AppKit creates.
        created.title = navigation.route.title
        // A standard window: the sidebar, the unified toolbar and the backgrounds are the system's.
        created.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        created.toolbarStyle = .unified
        // The design's 760x540 minimum and 900x640 start, brought down to the screen the window opens on.
        let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
        let sizes = visible.map(ScreenFit.mainWindow(visible:))
        created.contentMinSize = sizes?.minimum ?? CGSize(width: 760, height: 540)
        created.setContentSize(sizes?.initial ?? CGSize(width: 900, height: 640))
        created.center()
        // A frame saved on a larger screen is used as long as it fits this one; AppKit then keeps it on the screen.
        created.setFrameAutosaveName("GlassWorkMain")
        created.isReleasedWhenClosed = false
        observe(created)
        return created
    }

    /// Hidden behind other windows, minimized or closed all count as not showing.
    private func observe(_ window: NSWindow) {
        let names: [Notification.Name] = [
            NSWindow.didChangeOcclusionStateNotification, NSWindow.didMiniaturizeNotification,
            NSWindow.didDeminiaturizeNotification, NSWindow.willCloseNotification,
        ]
        observers = names.map { name in
            NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] note in
                let isClosing = note.name == NSWindow.willCloseNotification
                MainActor.assumeIsolated {
                    self?.reportVisibleSection(isClosing: isClosing)
                    if isClosing {
                        self?.release()
                    }
                }
            }
        }
    }

    /// A closed window's SwiftUI tree, charts and backing store hold tens of MB; the next `show()` builds it again.
    /// Its size and place are kept by the autosave name.
    private func release() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        // After the close finishes, so AppKit is done with the window.
        DispatchQueue.main.async { [weak self] in
            guard let self, let window, !window.isVisible else { return }
            window.contentViewController = nil
            window.contentView = nil
            self.window = nil
        }
    }

    private func reportVisibleSection(isClosing: Bool = false) {
        let isVisible = !isClosing && window?.isVisible == true && window?.isMiniaturized == false
            && window?.occlusionState.contains(.visible) == true
        model.mainWindowChanged(visibleSection: isVisible ? navigation.route.section : nil)
    }
}

/// What each section shows. A new section needs only a line here.
private struct MainWindowContent: View {
    let route: MainRoute
    let model: AppModel
    let navigation: MainNavigation

    var body: some View {
        switch route.section {
        case .updates: UpdatesPage(model: model.monitor.softwareUpdates, store: model.store)
        case .apps: apps
        case .clipboard: ClipboardSection(store: model.monitor.clipboard)
        case .widgets:
            WidgetsSetupSection(
                store: model.store,
                agenda: model.monitor.agenda,
                rates: model.monitor.rates,
                weather: model.monitor.weather,
                everyday: model.monitor.everyday,
                player: model.monitor.nowPlaying,
                snapshot: { model.monitor.widgetSnapshot(for: Set(WidgetKind.allCases)) },
                loadDesktopCounts: Self.desktopWidgetCounts,
                featureOptions: { kind in
                    AnyView(WidgetsPane(
                        store: model.store, personal: model.monitor.personal,
                        activity: model.monitor.activity, kind: kind
                    ))
                }
            ) {
                WidgetsPane(store: model.store, personal: model.monitor.personal, activity: model.monitor.activity)
            }
        case .dock:
            DockSetupSection(store: model.store, monitor: model.monitor) {
                DockOptionsPane(store: model.store)
            }
        case .unlock:
            SectionPlaceholder(
                .unlock,
                heading: loc("Unlock this Mac"),
                note: loc("How this will work is not decided yet."),
                title: loc("To be designed"),
                detail: loc("Nothing here stores your password until the method and its risks are agreed.")
            )
        case .windowTiles: WindowTilesPage(store: model.store, shortcuts: model.shortcuts)
        case .networkProtection: NetworkProtectionPage(controller: model.monitor.netGuard, legacy: model.legacyFilter)
        case .overview: OverviewSection(monitor: model.monitor)
        case .menuBar, .settings:
            SettingsRoot(
                section: route.section,
                store: model.store,
                monitor: model.monitor,
                fans: model.fans,
                shortcuts: model.shortcuts,
                updates: model.updates,
                navigation: model.settingsNavigation,
                openSection: { navigation.go(to: MainRoute(section: $0)) },
                hiddenBar: model.statusBar.hiddenBar.model
            )
            .id(route.section)
        }
    }

    /// How many of each widget are on the desktop now.
    private static func desktopWidgetCounts() async -> [WidgetKind: Int] {
        guard let widgets = try? await WidgetCenter.shared.currentConfigurations() else { return [:] }
        return widgets.reduce(into: [:]) { counts, widget in
            if let kind = WidgetKind(rawValue: widget.kind) { counts[kind, default: 0] += 1 }
        }
    }

    @ViewBuilder
    private var apps: some View {
        if let item = route.item {
            AppDetail(id: item.id, name: item.title, monitor: model.monitor).id(item.id)
        } else {
            AppsSection(monitor: model.monitor) { app in
                navigation.go(to: MainRoute(section: .apps, item: .init(id: app.id, title: app.name)))
            }
        }
    }
}
