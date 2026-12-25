import GlassWorkCore
import Observation
import SwiftUI

/// Localized labels and artwork for the main window sections.
public extension MainSection {
    var title: String {
        switch self {
        case .updates: loc("Updates")
        case .overview: loc("Overview")
        case .apps: loc("Apps")
        case .clipboard: loc("Clipboard")
        case .windowTiles: loc("Window Tiles")
        case .networkProtection: loc("Network Protection")
        case .unlock: loc("Unlock")
        case .menuBar: loc("Menu Bar")
        case .widgets: loc("Widgets")
        case .dock: loc("Dock")
        case .settings: loc("Settings")
        }
    }

    internal var symbol: String {
        switch self {
        case .updates: "arrow.down.circle"
        case .overview: "gauge.with.dots.needle.33percent"
        case .apps: "square.stack.3d.up"
        case .clipboard: "list.clipboard"
        case .windowTiles: "rectangle.split.2x2"
        case .networkProtection: "shield.lefthalf.filled"
        case .unlock: "lock.open"
        case .menuBar: "menubar.rectangle"
        case .widgets: "square.grid.2x2"
        case .dock: "dock.rectangle"
        case .settings: "gearshape"
        }
    }

    /// The sidebar tile's asset, exported from the design.
    internal var glyphAsset: String {
        switch self {
        case .updates: ""
        case .overview: "MainNavOverview"
        case .apps: "MainNavApps"
        case .clipboard: "MainNavClipboard"
        case .windowTiles: "MainNavWindowTiles"
        case .networkProtection: ""
        case .unlock: "MainNavUnlock"
        case .menuBar: "MainNavMenuBar"
        case .widgets: "MainNavWidgets"
        case .dock: "MainNavDock"
        case .settings: "MainNavSettings"
        }
    }

    internal var tint: Color {
        switch self {
        case .overview, .settings: Palette.gray
        case .apps, .menuBar, .updates: Palette.blue
        case .clipboard, .windowTiles: Palette.teal
        case .networkProtection: Palette.green
        case .unlock: Palette.red
        case .widgets: Palette.purple
        case .dock: Color(red: 0x10 / 255, green: 0xB9 / 255, blue: 0x81 / 255)
        }
    }

    /// The sections under "Set up" in the sidebar: what GlassWork puts on screen, and its settings.
    var isSetUp: Bool {
        [.menuBar, .widgets, .dock, .settings].contains(self)
    }

    /// Settings pages live in two sections: the menu bar modules, and everything else.
    var hasSettingsPages: Bool {
        self == .menuBar || self == .settings
    }

    /// What this section reads while it is on screen. The rest of the app does not ask for most of it.
    var monitorDemand: MonitorDemand {
        var demand = MonitorDemand()
        switch self {
        case .apps:
            demand.cpu = true
            demand.memory = true
            demand.liveApps = true
        case .overview:
            demand.cpu = true
            demand.memory = true
            demand.network = true
            demand.disk = true
            demand.sensors = true
            demand.liveApps = true
        default:
            break
        }
        return demand
    }
}

public extension MainRoute {
    var title: String {
        guard let item else { return section.title }
        return "\(section.title) › \(item.title)"
    }
}

/// Places visited, for the back and forward buttons. Going somewhere new drops what lay ahead.
struct RouteHistory: Equatable {
    private(set) var routes: [MainRoute]
    private(set) var position = 0

    /// Enough to walk back through a session without growing for as long as the app stays open.
    private static let limit = 50

    init(start: MainRoute) {
        routes = [start]
    }

    var current: MainRoute {
        routes[position]
    }

    var canGoBack: Bool {
        position > 0
    }

    var canGoForward: Bool {
        position < routes.count - 1
    }

    mutating func go(to route: MainRoute) {
        guard route != current else { return }
        routes.removeSubrange((position + 1)...)
        routes.append(route)
        if routes.count > Self.limit {
            routes.removeFirst()
        }
        position = routes.count - 1
    }

    mutating func goBack() {
        if canGoBack {
            position -= 1
        }
    }

    mutating func goForward() {
        if canGoForward {
            position += 1
        }
    }
}

/// What the main window shows. The app reads it to know when a section's data is on screen.
@MainActor
@Observable
public final class MainNavigation {
    private var history: RouteHistory

    /// Called after every move.
    @ObservationIgnored public var onChange: (() -> Void)?

    public init(start: MainRoute = MainRoute(section: .overview)) {
        history = RouteHistory(start: start.availableRoute)
    }

    public var route: MainRoute {
        history.current
    }

    public var canGoBack: Bool {
        history.canGoBack
    }

    public var canGoForward: Bool {
        history.canGoForward
    }

    public func go(to route: MainRoute) {
        history.go(to: route.availableRoute)
        onChange?()
    }

    public func goBack() {
        history.goBack()
        onChange?()
    }

    public func goForward() {
        history.goForward()
        onChange?()
    }
}
