import Foundation

/// Why the hidden menu bar items show by themselves for a moment.
public enum HiddenBarPeekReason: Sendable, Equatable, Hashable {
    /// The Mac started running on battery.
    case unplugged
    case vpnConnected
    /// A calendar event starts soon.
    case eventSoon
    /// What a hidden item says about itself changed.
    case itemChanged
}

/// What the app last read, for `HiddenBarPeekWatch`. Nil means not known, not off.
public struct HiddenBarPeekReading: Sendable, Equatable {
    public var isOnBattery: Bool?
    public var isVPNConnected: Bool?
    public var events: [AgendaEvent] = []
    /// What each hidden item says about itself, by `HiddenBarItem.pictureKey`. Nil when the menu bar was not read.
    public var hiddenLabels: [String: String]?

    public init(
        isOnBattery: Bool? = nil,
        isVPNConnected: Bool? = nil,
        events: [AgendaEvent] = [],
        hiddenLabels: [String: String]? = nil
    ) {
        self.isOnBattery = isOnBattery
        self.isVPNConnected = isVPNConnected
        self.events = events
        self.hiddenLabels = hiddenLabels
    }
}

/// Decides when the hidden items show for a moment. Pure: the clock and the readings are passed in.
///
/// A change counts only when it is seen happen: the first reading after launch, or after an option is turned
/// on, only sets the starting point. An event is the exception: one already less than 10 minutes away still
/// shows the items once.
public struct HiddenBarPeekWatch: Sendable, Equatable {
    /// How long before an event starts the items show.
    public static let eventLead: TimeInterval = 10 * 60
    /// How long an item's change keeps them shown.
    public static let itemSeconds = 5
    /// An item whose text changes more often than this, as a running figure or a minute-by-minute time does, is
    /// not news when it changes. Well over a minute, as the menu bar is read every 15 seconds.
    public static let steadyFor: TimeInterval = 150

    private var wasOnBattery: Bool?
    private var wasVPNConnected: Bool?
    /// Events already shown for, by id and start (so a moved event shows again), with that start.
    private var shownEvents: [String: Date] = [:]
    private var labels: [String: String] = [:]
    private var steadySince: [String: Date] = [:]

    public init() {}

    /// The reasons to show the items now, given the options in `settings`.
    public mutating func update(
        _ reading: HiddenBarPeekReading,
        settings: HidingSettings,
        now: Date
    ) -> Set<HiddenBarPeekReason> {
        var reasons: Set<HiddenBarPeekReason> = []
        guard settings.isEnabled else {
            reset()
            return reasons
        }
        if settings.peeksOnBattery {
            if let battery = reading.isOnBattery {
                if battery, wasOnBattery == false {
                    reasons.insert(.unplugged)
                }
                wasOnBattery = battery
            }
        } else {
            wasOnBattery = nil
        }
        if settings.peeksOnVPN {
            if let connected = reading.isVPNConnected {
                if connected, wasVPNConnected == false {
                    reasons.insert(.vpnConnected)
                }
                wasVPNConnected = connected
            }
        } else {
            wasVPNConnected = nil
        }
        if settings.peeksBeforeEvents, checkEvents(reading.events, now: now) {
            reasons.insert(.eventSoon)
        }
        if settings.peeksOnItemChange {
            if let hidden = reading.hiddenLabels, checkLabels(hidden, now: now) {
                reasons.insert(.itemChanged)
            }
        } else {
            labels = [:]
            steadySince = [:]
        }
        return reasons
    }

    /// How long the items stay shown for these reasons: the usual delay, or the item's own moment when that is
    /// the only reason. Nil when there is none.
    public static func seconds(for reasons: Set<HiddenBarPeekReason>, settings: HidingSettings) -> Int? {
        guard !reasons.isEmpty else { return nil }
        if reasons == [.itemChanged] {
            return itemSeconds
        }
        return max(settings.autoHideSeconds, reasons.contains(.itemChanged) ? itemSeconds : 0)
    }

    /// The next moment an event comes within `eventLead`, so the caller can wake for it.
    public func nextEventDue(_ events: [AgendaEvent], settings: HidingSettings, now: Date) -> Date? {
        guard settings.isEnabled, settings.peeksBeforeEvents else { return nil }
        return events.filter { Self.counts($0) && shownEvents[Self.key($0)] == nil }
            .map { $0.start.addingTimeInterval(-Self.eventLead) }
            .filter { $0 > now }
            .min()
    }

    private mutating func checkEvents(_ events: [AgendaEvent], now: Date) -> Bool {
        var isDue = false
        for event in events where Self.counts(event) {
            let lead = event.start.addingTimeInterval(-Self.eventLead)
            guard lead <= now, now < event.start else { continue }
            if shownEvents.updateValue(event.start, forKey: Self.key(event)) == nil {
                isDue = true
            }
        }
        // Kept until the event starts, even when a reload of the calendar leaves it out for a moment.
        shownEvents = shownEvents.filter { $0.value > now }
        return isDue
    }

    private mutating func checkLabels(_ hidden: [String: String], now: Date) -> Bool {
        var changed = false
        for (key, label) in hidden {
            guard let old = labels[key] else {
                steadySince[key] = now
                continue
            }
            guard old != label else { continue }
            if let since = steadySince[key], now.timeIntervalSince(since) >= Self.steadyFor {
                changed = true
            }
            steadySince[key] = now
        }
        // An item shown or gone keeps no old text to compare with.
        labels = hidden
        steadySince = steadySince.filter { hidden[$0.key] != nil }
        return changed
    }

    private mutating func reset() {
        self = HiddenBarPeekWatch()
    }

    /// Timed events the user has not declined: an all-day event has no moment to show before.
    private static func counts(_ event: AgendaEvent) -> Bool {
        !event.isAllDay && !event.isDeclined
    }

    private static func key(_ event: AgendaEvent) -> String {
        "\(event.id)|\(event.start.timeIntervalSinceReferenceDate)"
    }
}
