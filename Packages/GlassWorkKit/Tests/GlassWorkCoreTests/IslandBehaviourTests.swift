import Foundation
@testable import GlassWorkCore
import Testing

@MainActor
struct IslandBehaviourTests {
    private let now = IslandFixtures.now

    @Test(arguments: [true, false])
    func newEventsExpandOnlyWhenEnabled(enabled: Bool) {
        let store = configuredStore(autoExpand: enabled)
        var input = IslandInput()
        input.battery = IslandFixtures.battery(onAC: false)
        store.update(input: input, now: now)
        input.battery = IslandFixtures.battery(onAC: true)
        store.update(input: input, now: now.addingTimeInterval(1))
        #expect(store.lifecycle.phase == (enabled ? .expanded : .compact))
        #expect(store.queue.events.map(\.kind) == [.charging])
    }

    @Test func trackChangesExpandButPositionRefreshesDoNot() {
        let store = configuredStore(autoExpand: true)
        var input = IslandInput()
        input.nowPlaying = NowPlayingSession(track: NowPlayingTrack(title: "One"), isPlaying: true)
        store.update(input: input, now: now)
        #expect(store.lifecycle.phase == .compact)
        input.nowPlaying?.elapsed = 1
        store.update(input: input, now: now.addingTimeInterval(1))
        #expect(store.lifecycle.phase == .compact)
        input.nowPlaying?.track.title = "Two"
        store.update(input: input, now: now.addingTimeInterval(2))
        #expect(store.lifecycle.phase == .expanded)
        #expect(store.lifecycle.nextDeadline == now.addingTimeInterval(10))
        input.nowPlaying?.elapsed = 7
        store.update(input: input, now: now.addingTimeInterval(7))
        #expect(store.lifecycle.nextDeadline == now.addingTimeInterval(10))
        store.tick(now: now.addingTimeInterval(10))
        #expect(store.lifecycle.phase == .compact)
    }

    @Test(arguments: [true, false])
    func timerFinishingCanReopenTheCard(enabled: Bool) {
        let store = configuredStore(autoExpand: enabled)
        var input = IslandInput()
        input.timers = [CountdownTimer(title: "Tea", duration: 60, start: now)]
        store.update(input: input, now: now)
        store.tick(now: now.addingTimeInterval(59.999))
        #expect(store.lifecycle.phase == .compact)
        store.tick(now: now.addingTimeInterval(60))
        #expect(store.lifecycle.phase == (enabled ? .expanded : .compact))
        store.lifecycle.escape()
        store.tick(now: now.addingTimeInterval(61))
        #expect(store.lifecycle.phase == .compact)
    }

    @Test func disabledKindsDoNotAutoExpandAndCompactChoicesKeepExpandedPages() {
        let store = configuredStore(autoExpand: true)
        var settings = IslandSettings()
        settings.automaticallyExpands = true
        settings.mutedEvents = IslandMutedKinds([.charging])
        settings.compactMutedEvents = IslandMutedKinds([.nowPlaying])
        store.apply(settings)
        var input = IslandInput()
        input.battery = IslandFixtures.battery(onAC: false)
        store.update(input: input, now: now)
        input.battery = IslandFixtures.battery(onAC: true)
        store.update(input: input, now: now.addingTimeInterval(1))
        #expect(store.queue.events.isEmpty)
        #expect(store.lifecycle.phase == .idle)
        settings.automaticallyExpands = false
        store.apply(settings)
        input.nowPlaying = NowPlayingSession(track: NowPlayingTrack(title: "One"), isPlaying: true)
        store.update(input: input, now: now.addingTimeInterval(2))
        #expect(store.lifecycle.phase == .idle)
        #expect(store.queue.wings.left == nil)
        #expect(store.queue.pages.map(\.kind) == [.nowPlaying])
        store.lifecycle.clicked()
        #expect(store.lifecycle.phase == .expanded)
    }

    @Test func meetingLeadPriorityAndDurationUseSavedOptions() {
        let store = configuredStore(autoExpand: false)
        var settings = IslandSettings()
        settings.meetingLeadMinutes = 15
        settings.eventPriorities["charging"] = -1
        settings.eventDurations["charging"] = 15
        store.apply(settings)
        var input = IslandInput()
        input.battery = IslandFixtures.battery(onAC: false)
        input.calendarEvents = [IslandFixtures.event(startsIn: 600, endsIn: 1800)]
        store.update(input: input, now: now)
        #expect(store.queue.events.map(\.kind) == [.meeting])
        input.battery = IslandFixtures.battery(onAC: true)
        store.update(input: input, now: now.addingTimeInterval(1))
        #expect(store.queue.wings.left?.kind == .charging)
        #expect(store.queue.wings.left?.expires == now.addingTimeInterval(16))
        settings.meetingLeadMinutes = 5
        store.apply(settings)
        store.update(input: input, now: now.addingTimeInterval(2))
        #expect(!store.queue.events.contains { $0.kind == .meeting })
    }

    @Test func shelfDropsRespectAutoExpansionAndResetKeepsPreferences() {
        let store = configuredStore(autoExpand: true)
        store.showShelfDrop(count: 2, now: now)
        #expect(store.lifecycle.phase == .expanded)
        store.reset()
        #expect(store.lifecycle.phase == .idle)
        #expect(store.queue.events.isEmpty)
        #expect(store.lifecycle.automaticallyExpands)
        #expect(store.lifecycle.expandedDuration == 8)
        store.lifecycle.clicked()
        #expect(store.lifecycle.phase == .expanded)
    }

    @Test func automaticCardKeepsItsEventUntilTheExpansionDeadline() {
        let store = configuredStore(autoExpand: true)
        store.update(input: IslandInput(), now: now)
        var input = IslandInput()
        input.clipboardEntry = IslandFixtures.clipboard()
        store.update(input: input, now: now)
        store.tick(now: now.addingTimeInterval(5))
        #expect(store.lifecycle.phase == .expanded)
        #expect(store.queue.pages.map(\.kind) == [.copied])
        store.tick(now: now.addingTimeInterval(8))
        #expect(store.lifecycle.phase == .idle)
        #expect(store.queue.events.isEmpty)
    }

    @Test func quietContextsSuppressAutomaticOpeningWithoutDroppingEvents() {
        let store = configuredStore(autoExpand: true)
        var input = IslandInput()
        input.suppressesAutomaticExpansion = true
        store.update(input: input, now: now)
        input.clipboardEntry = IslandFixtures.clipboard()
        store.update(input: input, now: now)
        #expect(store.lifecycle.phase == .compact)
        #expect(store.queue.events.map(\.kind) == [.copied])
        store.lifecycle.clicked()
        #expect(store.lifecycle.phase == .expanded)
        store.lifecycle.escape()
        input.suppressesAutomaticExpansion = false
        store.update(input: input, now: now.addingTimeInterval(1))
        #expect(store.lifecycle.phase == .compact)
    }

    @Test func sourceSelectionsFilterExistingModelsAndAllowAnEmptyCalendarSet() {
        var settings = IslandSettings()
        settings.calendarIDs = ["work"]
        var input = IslandInput()
        var work = IslandFixtures.event("work-event", startsIn: 100, endsIn: 200)
        work.calendarID = "work"
        var home = work
        home.id = "home-event"
        home.calendarID = "home"
        input.calendarEvents = [work, home]
        let store = IslandStore()
        store.apply(settings)
        store.update(input: input, now: now)
        #expect(store.queue.pages.map(\.id) == ["meeting:work-event"])
        input.applySources(settings)
        #expect(input.calendarEvents == [work])
        #expect(IslandMiniReading.readings(from: input, now: now)[.upNext]?.detail == work.title)
        settings.calendarIDs = []
        input.applySources(settings)
        #expect(input.calendarEvents.isEmpty)
    }

    @Test func excludedHeadphonesDoNotProduceEvents() {
        let store = configuredStore(autoExpand: true)
        var settings = IslandSettings()
        settings.automaticallyExpands = true
        settings.deviceOptions[ItemOption.excludedDevices] = "AirPods"
        store.apply(settings)
        var input = IslandInput()
        input.levels = SystemLevels(volume: 0.5, outputName: "Speakers")
        store.update(input: input, now: now)
        input.levels?.outputName = "AirPods"
        store.update(input: input, now: now.addingTimeInterval(1))
        #expect(store.queue.events.isEmpty)
        #expect(store.lifecycle.phase == .idle)
    }

    private func configuredStore(autoExpand: Bool) -> IslandStore {
        var settings = IslandSettings()
        settings.automaticallyExpands = autoExpand
        settings.expandedDuration = 8
        let store = IslandStore()
        store.apply(settings)
        return store
    }
}
