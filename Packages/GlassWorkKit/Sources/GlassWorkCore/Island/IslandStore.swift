import Foundation
import Observation

@MainActor
@Observable
public final class IslandStore {
    public private(set) var queue = IslandQueue()
    public var lifecycle: IslandLifecycle
    public private(set) var page = 0
    /// Files being dragged over the notch; the island shows the drop zone while this is set.
    public private(set) var dropPreview: IslandDropPreview?
    /// A window being dragged to the notch; the island shows the layouts while this is set.
    public private(set) var windowDrop: IslandWindowDrop?

    /// The chosen mini widgets and what each says, for the card opened with no event on screen.
    public var miniWidgets = IslandMiniSet()
    public private(set) var miniReadings: [IslandMiniWidget: IslandMiniReading] = [:]
    /// Whether the opened card lists the widgets to choose from instead of showing them.
    public var isEditingWidgets = false
    public private(set) var showsCompactLabels = true

    @ObservationIgnored private var previous: IslandInput?
    @ObservationIgnored private var lastTick: Date?
    @ObservationIgnored private var meetingLeadMinutes = 5
    @ObservationIgnored private var eventDurations: [String: TimeInterval] = [:]
    @ObservationIgnored private var deviceSelection = DeviceSelection()
    @ObservationIgnored private var sourceSettings = IslandSettings()
    @ObservationIgnored private var suppressesAutomaticExpansion = false
    @ObservationIgnored private var automaticallyPresentedID: String?
    @ObservationIgnored private var dismissedOngoing: Set<String> = []

    @ObservationIgnored private var snoozedUntil: [String: Date] = [:]

    /// The kinds the user turned off: they never reach the queue.
    public private(set) var mutedKinds: Set<IslandEventKind> = []
    /// How long an event that passes stays on screen.
    @ObservationIgnored public var transientDuration = IslandEventBuilder.transientDuration

    public init(hoverToExpand: Bool = false) {
        lifecycle = IslandLifecycle(hoverToExpand: hoverToExpand)
    }

    public func apply(_ settings: IslandSettings) {
        var state = lifecycle
        state.apply(settings)
        if state != lifecycle { lifecycle = state }
        if miniWidgets != settings.miniWidgets { miniWidgets = settings.miniWidgets }
        if showsCompactLabels != settings.showsCompactLabels { showsCompactLabels = settings.showsCompactLabels }
        var next = queue
        next.compactMutedKinds = settings.compactMutedEvents.kinds
        next.priorities = settings.eventPriorities
        if next != queue { queue = next }
        setMutedKinds(settings.mutedEvents.kinds)
        transientDuration = settings.eventDuration.seconds
        meetingLeadMinutes = settings.meetingLeadMinutes
        eventDurations = settings.eventDurations
        deviceSelection = DeviceSelection(options: settings.deviceOptions)
        sourceSettings = settings
        let kept = queue.events.filter(admits)
        if kept != queue.events { queue.events = kept }
        synchronize()
    }

    public func update(input: IslandInput, now: Date) {
        var input = input
        input.applySources(sourceSettings)
        suppressesAutomaticExpansion = input.suppressesAutomaticExpansion
        snoozedUntil = snoozedUntil.filter { $0.value > now }
        let built = IslandEventBuilder.events(
            current: input, previous: previous, now: now, duration: transientDuration,
            meetingLeadMinutes: meetingLeadMinutes
        ).filter(admits).map { event in
            var event = event
            if event.expires != nil { event.expires = event.since.addingTimeInterval(duration(for: event.kind)) }
            return event
        }
        let arrivals = previous == nil ? [] : built.filter(isNewEvent)
        let active = Set(built.filter { !$0.isTransition }.map(\.id))
        dismissedOngoing.formIntersection(active)
        var merged = queue.events.filter { $0.isTransition && survives($0, input: input) }
        for var event in built where !dismissedOngoing.contains(event.id) && snoozedUntil[event.id] == nil {
            // Refresh payloads without changing how long a continuous event has been present.
            if !event.isTransition, let old = queue.events.first(where: { $0.id == event.id }) {
                event.since = old.since
            }
            merged.removeAll { $0.id == event.id }
            merged.append(event)
        }
        let context = IslandContext(input: input, now: now)
        merged = merged.map { event in
            var event = event
            var refreshed = context
            if case let .copied(entry) = event.detail, let current = input.clipboardEntry, current.id == entry.id {
                event.detail = .copied(current)
            }
            if case let .copied(entry) = event.detail, input.clipboardEntry?.id != entry.id {
                refreshed.clipboardPreview = event.context.clipboardPreview
                refreshed.clipboardImageURL = event.context.clipboardImageURL
            }
            event.context = refreshed
            return event
        }
        previous = input
        let readings = IslandMiniReading.readings(from: input, now: now)
        if readings != miniReadings {
            miniReadings = readings
        }
        // Observers redraw on every assignment, so an unchanged queue is not assigned: the surface stays
        // still while nothing happens.
        if merged != queue.events {
            queue.events = merged
        }
        tick(now: now)
        if let event = queue.ordered.first(where: { event in arrivals.contains { $0.id == event.id } }) {
            expandForEvent(event, now: now)
        }
    }

    public func tick(now: Date) {
        expandForFinishedTimer(now: now)
        lastTick = now
        var state = lifecycle
        state.tick(at: now)
        if state != lifecycle { lifecycle = state }
        var next = queue
        let held = lifecycle.isAutomaticallyExpanded ? automaticallyPresentedID : nil
        next.events.removeAll { $0.id != held && ($0.expires.map { $0 <= now } ?? false) }
        if next != queue { queue = next }
        synchronize()
        if isEditingWidgets, lifecycle.phase != .expanded { isEditingWidgets = false }
    }

    private func expandForFinishedTimer(now: Date) {
        if let lastTick, queue.events.contains(where: { event in
            guard case let .timers(timers) = event.detail else { return false }
            return timers.contains { timer in
                !timer.isPaused && timer.endDate.map { $0 > lastTick && $0 <= now } == true
            }
        }), let event = queue.events.first(where: { $0.kind == .timers }) { expandForEvent(event, now: now) }
    }

    public func dismiss(id: String) {
        if let event = queue.events.first(where: { $0.id == id }), !event.isTransition {
            dismissedOngoing.insert(id)
        }
        queue.dismiss(id: id)
        synchronize()
    }

    /// Suppresses this meeting, including its in-progress card, for five minutes.
    public func snoozeMeeting(id: String, now: Date) {
        guard let event = queue.events.first(where: { $0.id == id }),
              case let .meeting(meeting) = event.detail else { return }
        let until = now.addingTimeInterval(300)
        snoozedUntil["meeting:\(meeting.id)"] = until
        snoozedUntil["inProgress:\(meeting.id)"] = until
        queue.dismiss(id: id)
        synchronize()
    }

    public func beginDrop(_ preview: IslandDropPreview) {
        if preview != dropPreview {
            dropPreview = preview
        }
    }

    public func endDrop() {
        if dropPreview != nil {
            dropPreview = nil
        }
    }

    /// Opens the window card, or changes which layout it highlights.
    public func showWindowDrop(highlighting layout: TileLayout?) {
        let next = IslandWindowDrop(highlighted: layout)
        if next != windowDrop {
            windowDrop = next
        }
    }

    public func endWindowDrop() {
        if windowDrop != nil {
            windowDrop = nil
        }
    }

    /// Shows how many files just went onto the shelf. Drops within a few seconds add up.
    public func showShelfDrop(count: Int, now: Date) {
        guard count > 0 else { return }
        var total = count
        if let old = queue.events.first(where: { $0.id == "shelfDrop" }),
           case let .shelfDrop(earlier) = old.detail, old.expires.map({ $0 > now }) ?? false
        {
            total += earlier
        }
        let event = IslandEventBuilder.shelfDrop(count: total, now: now, duration: duration(for: .shelfDrop))
        guard admits(event) else { return }
        queue.events.removeAll { $0.id == "shelfDrop" }
        queue.events.append(event)
        synchronize()
        expandForEvent(event, now: now)
    }

    /// Turns kinds off or back on. Events of a kind just turned off leave the island at once.
    public func setMutedKinds(_ kinds: Set<IslandEventKind>) {
        guard kinds != mutedKinds else { return }
        mutedKinds = kinds
        let kept = queue.events.filter(admits)
        if kept != queue.events {
            queue.events = kept
            synchronize()
        }
    }

    /// Starts fresh after disabling the surface; old transitions must not replay on re-enable.
    public func reset() {
        previous = nil
        queue.events = []
        var fresh = lifecycle
        fresh.reset()
        lifecycle = fresh
        isEditingWidgets = false
        miniReadings = [:]
        page = 0
        dropPreview = nil
        windowDrop = nil
        dismissedOngoing = []
        snoozedUntil = [:]
        lastTick = nil
        automaticallyPresentedID = nil
        suppressesAutomaticExpansion = false
    }

    public func showPage(_ index: Int) {
        let clamped = min(max(index, 0), max(queue.events.count - 1, 0))
        if clamped != page {
            page = clamped
        }
    }

    private func synchronize() {
        var state = lifecycle
        state.eventsChanged(hasEvents: !queue.compactEvents.isEmpty)
        if state != lifecycle {
            lifecycle = state
        }
        showPage(page)
    }

    private func isNewEvent(_ event: IslandEvent) -> Bool {
        guard let old = queue.events.first(where: { $0.id == event.id }) else { return true }
        if event.isTransition { return old.since != event.since }
        if case let .nowPlaying(session) = event.detail, case let .nowPlaying(earlier) = old.detail {
            return session.track != earlier.track || session.bundleID != earlier.bundleID
        }
        return false
    }

    private func duration(for kind: IslandEventKind) -> TimeInterval {
        guard let value = eventDurations[kind.rawValue], value > 0 else { return transientDuration }
        return IslandSettings.bounded(value, within: 1 ... 30, fallback: transientDuration)
    }

    private func expandForEvent(_ event: IslandEvent, now: Date) {
        guard !suppressesAutomaticExpansion else { return }
        let wasExpanded = lifecycle.phase == .expanded
        var state = lifecycle
        state.eventArrived(at: now)
        if state != lifecycle { lifecycle = state }
        if !wasExpanded, lifecycle.phase == .expanded,
           let index = queue.pages.firstIndex(where: { $0.id == event.id })
        {
            automaticallyPresentedID = event.id
            showPage(index)
        }
    }

    /// The one gate between what happened and the queue.
    private func admits(_ event: IslandEvent) -> Bool {
        guard !mutedKinds.contains(event.kind) else { return false }
        if case let .headphones(name, batteries) = event.detail {
            if !batteries.isEmpty { return true }
            return !deviceSelection.excluded.contains { $0.hasPrefix(name) || name.hasPrefix($0) }
        }
        return true
    }

    private func survives(_ event: IslandEvent, input: IslandInput) -> Bool {
        switch event.detail {
        case .network(.wifiLost): input.wifi?.link == nil
        case .network(.vpnOff): input.vpn?.isConnected != true
        default: true
        }
    }
}
