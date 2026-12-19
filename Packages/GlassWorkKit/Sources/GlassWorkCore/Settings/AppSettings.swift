import Foundation

public enum ModuleGroup: String, Codable, CaseIterable, Sendable {
    case system, developer, yourDay, everyday, extra
}

/// Every menu bar module. The raw value is stored in settings.json, so it must not change.
public enum ModuleID: String, Codable, CaseIterable, Sendable, Identifiable {
    case overview, cpu, memory, disk, network, battery, gpu, sensors, fans, updates
    case aiUsage, git, devServers, docker, ping, vpn, wifi, uptime
    case calendar, worldClocks, timers, keepAwake, nowPlaying, endsIn
    case notes, todos, countdown, stopwatch, shelf, colours, appearance
    case deviceBatteries, eject, sunMoon, date, clipboard
    case weather, rates
    /// Dock-only information cards: they have no menu bar item and no Hub tile.
    case sound, micCamera
    /// Dock-only focus widgets.
    case counter, breathe, screenTime
    /// Dock-only everyday tools.
    case qrCode, generator, textTools
    /// Dock-only helpers for everyday tasks.
    case shortcuts, calculator, emoji, dictionary, converter
    /// Dock-only developer widgets.
    case github, endpoints, simulators, timestamp
    /// Dock-only personal widgets.
    case photoFrame, mirror

    public var id: String {
        rawValue
    }

    public var group: ModuleGroup {
        switch self {
        case .overview, .cpu, .memory, .disk, .network, .battery, .gpu, .sensors, .fans, .updates: .system
        case .aiUsage, .git, .devServers, .docker, .ping, .vpn, .wifi, .uptime: .developer
        case .calendar, .worldClocks, .timers, .keepAwake, .nowPlaying, .endsIn: .yourDay
        case .weather, .rates: .extra
        case .github, .endpoints, .simulators, .timestamp: .developer
        default: .everyday
        }
    }
}

public enum ModuleMode: String, Codable, CaseIterable, Sendable {
    case menuBar, hubOnly, off
}

public enum DisplayStyle: String, Codable, CaseIterable, Sendable {
    case symbol, figure, graph, graphAndFigure, labelled
}

public enum NumberStyle: String, Codable, CaseIterable, Sendable {
    case compact, precise
}

public struct ModuleSettings: Codable, Sendable, Equatable, Identifiable {
    public var id: ModuleID
    public var mode: ModuleMode
    public var style: DisplayStyle
    /// Module-specific choices, such as which sensor the item shows.
    public var options: [String: String]

    public init(id: ModuleID, mode: ModuleMode, style: DisplayStyle, options: [String: String] = [:]) {
        self.id = id
        self.mode = mode
        self.style = style
        self.options = options
    }
}

public struct HidingSettings: Codable, Sendable, Equatable {
    /// On for new installs: the separator starts right next to the GlassWork icon, so everything left of it
    /// is in the Hidden Bar. Settings saved before without the key keep hiding off.
    public var isEnabled = true
    public var autoHideSeconds = 10
    /// A second separator to the left of the first. What is dragged left of it stays hidden when the bar opens.
    public var hasAlwaysHidden = false
    /// Opens the hidden items when the pointer rests at the separator.
    public var showsOnHover = false
    public var hoverDelay = HiddenBarHoverDelay.medium
    /// The separator shows how many items are hidden while they are. Read through Accessibility.
    public var showsHiddenCount = false
    /// The hidden items show for a moment when the Mac starts running on battery.
    public var peeksOnBattery = false
    /// The hidden items show for a moment when a VPN connects.
    public var peeksOnVPN = false
    /// The hidden items show for a moment 10 minutes before a calendar event.
    public var peeksBeforeEvents = false
    /// The hidden items show for a moment when what a hidden item says about itself changes.
    public var peeksOnItemChange = false

    public init() {}

    /// Something has to show the hidden items now and then.
    public var peeks: Bool {
        peeksOnBattery || peeksOnVPN || peeksBeforeEvents || peeksOnItemChange
    }

    /// Hiding turned off, as an older version saved it.
    public static var off: HidingSettings {
        var settings = HidingSettings()
        settings.isEnabled = false
        return settings
    }

    /// Missing keys keep their defaults, so settings from an older version still load.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        isEnabled = try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? false
        autoHideSeconds = try container.decodeIfPresent(Int.self, forKey: .autoHideSeconds) ?? 10
        hasAlwaysHidden = try container.decodeIfPresent(Bool.self, forKey: .hasAlwaysHidden) ?? false
        showsOnHover = try container.decodeIfPresent(Bool.self, forKey: .showsOnHover) ?? false
        hoverDelay = (try? container.decodeIfPresent(HiddenBarHoverDelay.self, forKey: .hoverDelay)) ?? .medium
        showsHiddenCount = (try? container.decodeIfPresent(Bool.self, forKey: .showsHiddenCount)) ?? false
        peeksOnBattery = (try? container.decodeIfPresent(Bool.self, forKey: .peeksOnBattery)) ?? false
        peeksOnVPN = (try? container.decodeIfPresent(Bool.self, forKey: .peeksOnVPN)) ?? false
        peeksBeforeEvents = (try? container.decodeIfPresent(Bool.self, forKey: .peeksBeforeEvents)) ?? false
        peeksOnItemChange = (try? container.decodeIfPresent(Bool.self, forKey: .peeksOnItemChange)) ?? false
    }
}

/// How the Hub lays out its tiles.
public struct HubSettings: Codable, Sendable, Equatable {
    public var isGrouped = true
    public var tileSize = PanelSize.medium
    public var showsMenuBarModules = true

    public init() {}

    /// Missing keys keep their defaults, so a hand edit of one key does not reset the others.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        isGrouped = try container.decodeIfPresent(Bool.self, forKey: .isGrouped) ?? true
        tileSize = try container.decodeIfPresent(PanelSize.self, forKey: .tileSize) ?? .medium
        showsMenuBarModules = try container.decodeIfPresent(Bool.self, forKey: .showsMenuBarModules) ?? true
    }
}

/// Threshold notifications. macOS asks for permission when these are first turned on.
public struct AlertSettings: Codable, Sendable, Equatable {
    public var isEnabled = false
    public var lowBatteryPercent = 10
    public var highTemperature = 95

    public init() {}
}

public struct IslandSettings: Codable, Sendable, Equatable {
    public var isEnabled = true
    public var expandsOnHover = false
    public var miniWidgets = IslandMiniSet()
    /// What the island does not react to.
    public var mutedEvents = IslandMutedKinds()
    public var eventDuration = IslandEventDuration.normal
    /// Files dropped on the notch go to the Shelf; it also needs the Shelf module on.
    public var dropsOnShelf = true

    public init() {}

    /// Missing keys keep their defaults, so a file from an older version reacts to everything.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        isEnabled = try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        expandsOnHover = try container.decodeIfPresent(Bool.self, forKey: .expandsOnHover) ?? false
        miniWidgets = try container.decodeIfPresent(IslandMiniSet.self, forKey: .miniWidgets) ?? IslandMiniSet()
        mutedEvents = try container.decodeIfPresent(IslandMutedKinds.self, forKey: .mutedEvents)
            ?? IslandMutedKinds()
        eventDuration = (try? container.decodeIfPresent(IslandEventDuration.self, forKey: .eventDuration)) ?? .normal
        dropsOnShelf = (try? container.decodeIfPresent(Bool.self, forKey: .dropsOnShelf)) ?? true
    }

    /// What the island has to listen to for the events it reacts to.
    public var feedNeeds: IslandFeedNeeds {
        isEnabled ? IslandFeedNeeds(allowing: mutedEvents) : .none
    }
}

public struct AppSettings: Codable, Sendable, Equatable {
    public var version = 1
    public var sessionRestore = SessionRestoreBehavior.withUndo
    public var modules: [ModuleSettings]
    public var numberStyle: NumberStyle = .compact
    public var hiding = HidingSettings()
    public var alerts = AlertSettings()
    public var widgets = WidgetSettings()
    /// Lives here rather than in `widgets`, whose decoding fails on a key an older file does not have.
    public var personalWidgets = PersonalWidgetSettings()
    public var dock = DockSettings()
    public var weather = WeatherSettings()
    public var rates = RatesSettings()
    public var updates = UpdatesSettings()
    public var clipboard = ClipboardSettings()
    public var welcomeCompleted = false
    public var fans = FanSettings()
    public var charging = ChargingSettings()
    public var windowTiles = WindowTilesSettings()
    public var hub = HubSettings()
    public var island = IslandSettings()
    /// Off unless the user turns it on. See `DiagnosticLog`.
    public var keepsDiagnosticLog = false
    /// The app's icon in the Dock. Without it GlassWork keeps running from the menu bar, and its window still opens.
    public var showsInDock = true
    public var shortcuts = ShortcutSettings()
    public var regional = RegionalSettings()
    public var detachedPanels = DetachedPanelMemory()

    public init(modules: [ModuleSettings] = AppSettings.defaultModules) {
        self.modules = modules
    }

    /// First launch: Overview, CPU and Memory in the menu bar, developer modules off, the rest in the Hub.
    public static var defaultModules: [ModuleSettings] {
        let developerCollected = ModuleID.developerCollected
        return ModuleID.allCases.map { id in
            switch id {
            case .updates: ModuleSettings(id: id, mode: .off, style: .graphAndFigure)
            case .overview: ModuleSettings(id: id, mode: .menuBar, style: .graphAndFigure)
            case .cpu: ModuleSettings(id: id, mode: .menuBar, style: .graphAndFigure)
            case .memory: ModuleSettings(id: id, mode: .menuBar, style: .labelled)
            case _ where developerCollected.contains(id) || id.isDockOnly:
                ModuleSettings(id: id, mode: .off, style: .figure)
            default: ModuleSettings(id: id, mode: .hubOnly, style: .figure)
            }
        }
    }

    public func module(_ id: ModuleID) -> ModuleSettings? {
        modules.first { $0.id == id }
    }

    public mutating func update(_ id: ModuleID, _ change: (inout ModuleSettings) -> Void) {
        guard let index = modules.firstIndex(where: { $0.id == id }) else { return }
        change(&modules[index])
    }

    /// Adds modules introduced after the file was written and drops unknown ones.
    public mutating func normalize() {
        let known = Set(modules.map(\.id))
        modules += AppSettings.defaultModules.filter { !known.contains($0.id) }
    }
}

extension AppSettings {
    private enum CodingKeys: String, CodingKey {
        case version, modules, numberStyle, hiding, alerts, widgets, dock, weather, rates, clipboard, welcomeCompleted
        case fans, windowTiles, personalWidgets, hub, keepsDiagnosticLog, showsInDock, shortcuts, island, regional
        case detachedPanels, charging, sessionRestore, updates
    }

    /// Missing keys fall back to defaults so hand-edited files keep working.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            modules: container.decodeIfPresent([LossyModule].self, forKey: .modules)?
                .compactMap(\.value) ?? AppSettings.defaultModules
        )
        version = try container.decodeIfPresent(Int.self, forKey: .version) ?? 1
        numberStyle = try container.decodeIfPresent(NumberStyle.self, forKey: .numberStyle) ?? .compact
        hiding = try container.decodeIfPresent(HidingSettings.self, forKey: .hiding) ?? .off
        alerts = try container.decodeIfPresent(AlertSettings.self, forKey: .alerts) ?? AlertSettings()
        widgets = try container.decodeIfPresent(WidgetSettings.self, forKey: .widgets) ?? WidgetSettings()
        dock = try container.decodeIfPresent(DockSettings.self, forKey: .dock) ?? DockSettings()
        weather = try container.decodeIfPresent(WeatherSettings.self, forKey: .weather) ?? WeatherSettings()
        rates = try container.decodeIfPresent(RatesSettings.self, forKey: .rates) ?? RatesSettings()
        updates = try container.decodeIfPresent(UpdatesSettings.self, forKey: .updates) ?? UpdatesSettings()
        clipboard = try container.decodeIfPresent(ClipboardSettings.self, forKey: .clipboard) ?? ClipboardSettings()
        welcomeCompleted = try container.decodeIfPresent(Bool.self, forKey: .welcomeCompleted) ?? false
        // A broken hand edit of the fan section must not cost the rest of the file.
        fans = (try? container.decodeIfPresent(FanSettings.self, forKey: .fans)) ?? FanSettings()
        charging = (try? container.decodeIfPresent(ChargingSettings.self, forKey: .charging)) ?? ChargingSettings()
        windowTiles = (try? container.decodeIfPresent(WindowTilesSettings.self, forKey: .windowTiles))
            ?? WindowTilesSettings()
        personalWidgets = (try? container.decodeIfPresent(PersonalWidgetSettings.self, forKey: .personalWidgets))
            ?? PersonalWidgetSettings()
        hub = (try? container.decodeIfPresent(HubSettings.self, forKey: .hub)) ?? HubSettings()
        keepsDiagnosticLog = try container.decodeIfPresent(Bool.self, forKey: .keepsDiagnosticLog) ?? false
        showsInDock = try container.decodeIfPresent(Bool.self, forKey: .showsInDock) ?? true
        shortcuts = (try? container.decodeIfPresent(ShortcutSettings.self, forKey: .shortcuts)) ?? ShortcutSettings()
        island = (try? container.decodeIfPresent(IslandSettings.self, forKey: .island)) ?? IslandSettings()
        regional = (try? container.decodeIfPresent(RegionalSettings.self, forKey: .regional)) ?? RegionalSettings()
        detachedPanels = (try? container.decodeIfPresent(DetachedPanelMemory.self, forKey: .detachedPanels))
            ?? DetachedPanelMemory()
        sessionRestore = (try? container.decode(SessionRestoreBehavior.self, forKey: .sessionRestore)) ?? .withUndo
        normalize()
    }

    /// An entry for a module this version does not know is skipped instead of failing the file.
    private struct LossyModule: Decodable {
        let value: ModuleSettings?

        init(from decoder: Decoder) throws {
            value = try? ModuleSettings(from: decoder)
        }
    }
}
