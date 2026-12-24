import Foundation

public extension ModuleID {
    /// What can stand in the Dock as a widget. Left out: modules with nothing to show yet, and devices, whose
    /// read may raise a Bluetooth prompt and so stays a choice made in the menu bar.
    static var dockWidgets: [ModuleID] {
        allCases.filter { ![.appearance, .deviceBatteries].contains($0) }
    }

    /// Whether holding the tile has a card to open. The stopwatch is a switch with no panel behind it.
    var hasDockCard: Bool {
        self != .stopwatch
    }

    /// Whether a click can do something other than opening the card, so the card can be told to open instead.
    var hasQuickDockAction: Bool {
        [.timers, .nowPlaying, .counter, .devServers, .calendar, .endsIn].contains(self)
    }

    /// Cards that exist only in the Dock: no menu bar item, Hub tile or panel shortcut.
    var isDockOnly: Bool {
        switch self {
        case .sound, .micCamera, .counter, .breathe, .screenTime, .qrCode, .generator, .textTools: true
        case .shortcuts, .calculator, .emoji, .dictionary, .converter: true
        case .github, .endpoints, .simulators, .timestamp, .photoFrame, .mirror: true
        default: false
        }
    }
}

public extension WidgetKind {
    /// Widgets whose data a Dock widget shows too: the Dock's Photo Frame shows the widget's photos.
    static func inDock(_ docked: Set<ModuleID>) -> Set<WidgetKind> {
        docked.contains(.photoFrame) ? [.photoFrame] : []
    }
}

/// What the Dock knows when a widget is clicked.
public struct DockWidgetContext: Sendable, Equatable {
    public var timers: [CountdownTimer]
    public var devServers: DevServerReading?
    public var events: [AgendaEvent]
    /// Resolved by the Dock before dispatching its click.
    public var cardOptions: DockCardOptions = .init()
    /// The Counter adds one on a click, as its card has it set.
    public var countsOnClick: Bool

    public init(
        timers: [CountdownTimer] = [],
        devServers: DevServerReading? = nil,
        events: [AgendaEvent] = [],
        countsOnClick: Bool = false
    ) {
        self.countsOnClick = countsOnClick
        self.timers = timers
        self.devServers = devServers
        self.events = events
    }
}

/// What clicking a widget does. Keep Awake opens its card, where the switch is. Everything here is something the app
/// already does elsewhere: a click never
/// changes system settings, and developer modules stay read-only.
public enum DockWidgetClick: Sendable, Equatable {
    case showCard
    case perform(WidgetCommand.Action)
    case toggleStopwatch
    case togglePlayback
    case incrementCounter
    case open(URL)

    /// How early a call can be joined from the Dock.
    public static let joinWindow = 5.0 * 60

    public static func resolve(_ module: ModuleID, context: DockWidgetContext, at date: Date) -> DockWidgetClick {
        let options = context.cardOptions
        if options.opensCardOnClick, module.hasDockCard { return .showCard }
        return switch module {
        case .timers:
            .perform(
                context.timers.first
                    .map { .toggleTimer($0.id) } ?? .startTimer(seconds: Double(options.timerMinutes) * 60)
            )
        case .stopwatch: .toggleStopwatch
        case .nowPlaying: .togglePlayback
        case .counter: context.countsOnClick ? .incrementCounter : .showCard
        case .devServers: firstServer(context.devServers).map(DockWidgetClick.open) ?? .showCard
        case .calendar, .endsIn: joinableCall(context.events, at: date).map(DockWidgetClick.open) ?? .showCard
        default: .showCard
        }
    }

    private static func firstServer(_ reading: DevServerReading?) -> URL? {
        guard case let .servers(servers) = reading else { return nil }
        return servers.lazy.compactMap(\.url).first
    }

    /// The earliest call under way or about to start.
    private static func joinableCall(_ events: [AgendaEvent], at date: Date) -> URL? {
        events
            .filter { !$0.isDeclined && $0.end > date && $0.start.timeIntervalSince(date) <= joinWindow }
            .sorted { $0.start < $1.start }
            .lazy.compactMap(\.callURL).first
    }
}

/// Tells a click from press and hold on a tile.
///
/// A button fires on release, after the hold has already shown its card. So a release counts as a click unless
/// a hold came first. Leaving the tile forgets the hold: a release outside never reaches the button, and would
/// otherwise swallow the next real click.
public struct DockPress: Sendable, Equatable {
    /// Seconds, as the design has it.
    public static let holdDuration = 0.4

    private var didHold = false

    public init() {}

    public mutating func held() {
        didHold = true
    }

    public mutating func left() {
        didHold = false
    }

    /// Returns whether this release is a click.
    public mutating func released() -> Bool {
        defer { didHold = false }
        return !didHold
    }
}

public extension DockSettings {
    /// The widgets on show. Nothing while the Dock is off, so a stored Dock costs no reads, and only what the
    /// Dock offers, so a hand-edited file cannot start a read that may raise a prompt.
    var shownWidgets: Set<ModuleID> {
        guard isEnabled else { return [] }
        return Set(widgets).intersection(ModuleID.dockWidgets)
    }

    /// Widgets in Dock order.
    var widgets: [ModuleID] {
        items.compactMap { item in
            if case let .widget(module) = item {
                return module
            }
            return nil
        }
    }
}

public extension DockLayout {
    /// Replaces the Dock's widgets, in the given order, and leaves everything else where it is.
    static func setting(widgets: [ModuleID], in items: [DockItem]) -> [DockItem] {
        let rest = items.filter { item in
            if case .widget = item {
                return false
            }
            return true
        }
        var seen = Set<ModuleID>()
        return rest + widgets.filter { seen.insert($0).inserted }.map(DockItem.widget)
    }

    static func removing(_ item: DockItem, from items: [DockItem]) -> [DockItem] {
        if case let .app(app) = item, app.isFinder { return items }
        return items.filter { $0 != item }
    }
}
