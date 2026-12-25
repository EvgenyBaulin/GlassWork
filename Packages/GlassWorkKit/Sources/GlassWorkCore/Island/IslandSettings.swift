import Foundation

public enum IslandOpenMode: String, Codable, CaseIterable, Sendable {
    case hover, click, hoverOrClick

    public var allowsHover: Bool { self != .click }
    public var allowsClick: Bool { self != .hover }
}

public struct IslandSettings: Codable, Sendable, Equatable {
    public var isEnabled = true
    private var openModeID = IslandOpenMode.click.rawValue
    public var openMode: IslandOpenMode {
        get { IslandOpenMode(rawValue: openModeID) ?? .click }
        set { openModeID = newValue.rawValue }
    }

    /// Compatibility with files and callers using the original hover switch.
    public var expandsOnHover: Bool {
        get { openMode.allowsHover }
        set { openMode = newValue ? .hoverOrClick : .click }
    }

    public var hoverDelay: TimeInterval = IslandLifecycle.expandDelay
    public var automaticallyExpands = false
    public var expandedDuration: TimeInterval = 4
    public var meetingLeadMinutes = 5
    public var miniWidgets = IslandMiniSet()
    public var mutedEvents = IslandMutedKinds()
    /// Hidden only from the compact wings; these events remain available in the opened card.
    public var compactMutedEvents = IslandMutedKinds()
    public var showsCompactLabels = true
    public var eventDuration = IslandEventDuration.normal
    /// Zero inherits the global duration. String keys preserve kinds from newer versions.
    public var eventDurations: [String: TimeInterval] = Dictionary(
        uniqueKeysWithValues: IslandEventKind.allCases.map { ($0.rawValue, 0) }
    )
    /// Lower values take precedence. Missing entries use the kind's original importance.
    public var eventPriorities: [String: Int] = Dictionary(
        uniqueKeysWithValues: IslandEventKind.allCases.map { ($0.rawValue, $0.importance) }
    )
    public var dropsOnShelf = true
    /// Nil inherits the calendars already enabled in the Calendar module; an empty selection shows none.
    public var calendarIDs: [String]?
    public var weatherPlaceID: Int?
    public var deviceOptions: [String: String] = [ItemOption.excludedDevices: ""]
    public var quietApps: [String] = []
    public var quietInFullScreen = false

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case isEnabled, openMode, expandsOnHover, hoverDelay, automaticallyExpands, expandedDuration
        case meetingLeadMinutes, miniWidgets, mutedEvents, compactMutedEvents, showsCompactLabels
        case eventDuration, eventDurations, eventPriorities, dropsOnShelf
        case calendarIDs, weatherPlaceID, deviceOptions, quietApps, quietInFullScreen
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        isEnabled = (try? container.decode(Bool.self, forKey: .isEnabled)) ?? true
        let oldHover = (try? container.decode(Bool.self, forKey: .expandsOnHover)) ?? false
        openModeID = (try? container.decode(String.self, forKey: .openMode))
            ?? (oldHover ? IslandOpenMode.hoverOrClick.rawValue : IslandOpenMode.click.rawValue)
        hoverDelay = Self.bounded(
            (try? container.decode(Double.self, forKey: .hoverDelay)) ?? IslandLifecycle.expandDelay,
            within: 0 ... 1.5, fallback: IslandLifecycle.expandDelay
        )
        automaticallyExpands = (try? container.decode(Bool.self, forKey: .automaticallyExpands)) ?? false
        expandedDuration = Self.bounded(
            (try? container.decode(Double.self, forKey: .expandedDuration)) ?? 4, within: 1 ... 30, fallback: 4
        )
        meetingLeadMinutes = min(max((try? container.decode(Int.self, forKey: .meetingLeadMinutes)) ?? 5, 1), 60)
        miniWidgets = (try? container.decode(IslandMiniSet.self, forKey: .miniWidgets)) ?? IslandMiniSet()
        mutedEvents = (try? container.decode(IslandMutedKinds.self, forKey: .mutedEvents)) ?? IslandMutedKinds()
        compactMutedEvents = (try? container.decode(IslandMutedKinds.self, forKey: .compactMutedEvents))
            ?? IslandMutedKinds()
        showsCompactLabels = (try? container.decode(Bool.self, forKey: .showsCompactLabels)) ?? true
        eventDuration = (try? container.decode(IslandEventDuration.self, forKey: .eventDuration)) ?? .normal
        eventDurations = (try? container.decode([String: Double].self, forKey: .eventDurations)) ?? [:]
        eventPriorities = (try? container.decode([String: Int].self, forKey: .eventPriorities)) ?? [:]
        for kind in IslandEventKind.allCases {
            eventDurations[kind.rawValue] = eventDurations[kind.rawValue] ?? 0
            eventPriorities[kind.rawValue] = eventPriorities[kind.rawValue] ?? kind.importance
        }
        dropsOnShelf = (try? container.decode(Bool.self, forKey: .dropsOnShelf)) ?? true
        calendarIDs = try? container.decode([String].self, forKey: .calendarIDs)
        weatherPlaceID = try? container.decode(Int.self, forKey: .weatherPlaceID)
        deviceOptions = (try? container.decode([String: String].self, forKey: .deviceOptions))
            ?? [ItemOption.excludedDevices: ""]
        quietApps = (try? container.decode([String].self, forKey: .quietApps)) ?? []
        quietInFullScreen = (try? container.decode(Bool.self, forKey: .quietInFullScreen)) ?? false
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(isEnabled, forKey: .isEnabled)
        try container.encode(openModeID, forKey: .openMode)
        try container.encode(expandsOnHover, forKey: .expandsOnHover)
        try container.encode(hoverDelay, forKey: .hoverDelay)
        try container.encode(automaticallyExpands, forKey: .automaticallyExpands)
        try container.encode(expandedDuration, forKey: .expandedDuration)
        try container.encode(meetingLeadMinutes, forKey: .meetingLeadMinutes)
        try container.encode(miniWidgets, forKey: .miniWidgets)
        try container.encode(mutedEvents, forKey: .mutedEvents)
        try container.encode(compactMutedEvents, forKey: .compactMutedEvents)
        try container.encode(showsCompactLabels, forKey: .showsCompactLabels)
        try container.encode(eventDuration, forKey: .eventDuration)
        // Encode defaults for known kinds, so resetting an override also replaces its old JSON value.
        var durations = eventDurations
        var priorities = eventPriorities
        for kind in IslandEventKind.allCases {
            durations[kind.rawValue] = durations[kind.rawValue] ?? 0
            priorities[kind.rawValue] = priorities[kind.rawValue] ?? kind.importance
        }
        try container.encode(durations, forKey: .eventDurations)
        try container.encode(priorities, forKey: .eventPriorities)
        try container.encode(dropsOnShelf, forKey: .dropsOnShelf)
        // Explicit null replaces a previous source override during reset.
        try container.encode(calendarIDs, forKey: .calendarIDs)
        try container.encode(weatherPlaceID, forKey: .weatherPlaceID)
        try container.encode(deviceOptions, forKey: .deviceOptions)
        try container.encode(quietApps, forKey: .quietApps)
        try container.encode(quietInFullScreen, forKey: .quietInFullScreen)
    }

    public func duration(for kind: IslandEventKind) -> TimeInterval {
        guard let value = eventDurations[kind.rawValue], value > 0 else { return eventDuration.seconds }
        return Self.bounded(value, within: 1 ... 30, fallback: eventDuration.seconds)
    }

    public var feedNeeds: IslandFeedNeeds {
        isEnabled ? IslandFeedNeeds(allowing: mutedEvents) : .none
    }

    /// Full screen only matters while the island may open by itself, so it is not watched otherwise.
    public var watchesFullScreen: Bool {
        isEnabled && automaticallyExpands && quietInFullScreen
    }

    /// Whether the island must not open by itself now. `isFullScreen` is asked only when the answer matters.
    public func suppressesExpansion(frontAppID: String?, isFullScreen: () -> Bool) -> Bool {
        guard automaticallyExpands else { return false }
        if let frontAppID, quietApps.contains(frontAppID) { return true }
        return watchesFullScreen && isFullScreen()
    }

    static func bounded(_ value: Double, within range: ClosedRange<Double>, fallback: Double) -> Double {
        value.isFinite ? min(max(value, range.lowerBound), range.upperBound) : fallback
    }
}
