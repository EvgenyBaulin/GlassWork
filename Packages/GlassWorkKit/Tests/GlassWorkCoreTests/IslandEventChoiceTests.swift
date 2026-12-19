import Foundation
@testable import GlassWorkCore
import Testing

/// What the island reacts to, how long passing events stay, and which listeners run for it.
@MainActor
struct IslandEventChoiceTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    // MARK: Settings

    @Test func anOlderFileReactsToEverything() throws {
        let json = Data(#"{"isEnabled": true, "expandsOnHover": true, "miniWidgets": ["cpu"]}"#.utf8)
        let settings = try JSONDecoder().decode(IslandSettings.self, from: json)

        #expect(settings.expandsOnHover)
        #expect(settings.mutedEvents.kinds.isEmpty)
        #expect(settings.eventDuration == .normal)
        #expect(settings.dropsOnShelf)
        #expect(settings.feedNeeds == IslandFeedNeeds(allowing: IslandMutedKinds()))
    }

    @Test func anOlderWholeFileKeepsItsIslandAndMutesNothing() throws {
        let json = Data(#"{"version": 1, "island": {"isEnabled": false}}"#.utf8)
        let settings = try JSONDecoder().decode(AppSettings.self, from: json)

        #expect(!settings.island.isEnabled)
        #expect(settings.island.mutedEvents == IslandMutedKinds())
    }

    @Test func kindsFromANewerVersionAreKept() throws {
        let json = Data(#"{"mutedEvents": ["volume", "hologram"], "eventDuration": "eternal"}"#.utf8)
        var settings = try JSONDecoder().decode(IslandSettings.self, from: json)

        #expect(settings.mutedEvents.kinds == [.volume])
        #expect(settings.eventDuration == .normal)

        settings.mutedEvents.set(.copied, allowed: false)
        settings.mutedEvents.set(.volume, allowed: true)
        let again = try JSONDecoder().decode(IslandSettings.self, from: JSONEncoder().encode(settings))

        #expect(again.mutedEvents.ids == ["hologram", "copied"])
        #expect(again.mutedEvents.kinds == [.copied])
    }

    @Test func aBrokenListMutesNothing() throws {
        let json = Data(#"{"mutedEvents": "volume", "dropsOnShelf": "yes"}"#.utf8)
        let settings = try JSONDecoder().decode(IslandSettings.self, from: json)

        #expect(settings.mutedEvents.kinds.isEmpty)
        #expect(settings.dropsOnShelf)
    }

    @Test func durationsScaleTheOneConstant() {
        #expect(IslandEventDuration.normal.seconds == IslandEventBuilder.transientDuration)
        #expect(IslandEventDuration.short.seconds < IslandEventDuration.normal.seconds)
        #expect(IslandEventDuration.long.seconds > IslandEventDuration.normal.seconds)
    }

    // MARK: The filter

    @Test func aMutedKindNeverReachesTheQueue() {
        let store = IslandStore()
        store.setMutedKinds([.copied])
        store.update(input: IslandInput(), now: now)
        var input = IslandInput()
        input.clipboardEntry = IslandFixtures.clipboard()
        input.timers = [CountdownTimer(title: "Tea", duration: 300, start: now)]

        store.update(input: input, now: now)

        #expect(store.queue.events.map(\.kind) == [.timers])
    }

    @Test func mutingAKindTakesItsEventsOffAtOnce() {
        let store = IslandStore()
        store.update(input: IslandInput(), now: now)
        var input = IslandInput()
        input.clipboardEntry = IslandFixtures.clipboard()
        store.update(input: input, now: now)
        #expect(store.queue.events.map(\.kind) == [.copied])

        store.setMutedKinds([.copied])

        #expect(store.queue.events.isEmpty)
        #expect(store.lifecycle.phase == .idle)
    }

    @Test func turningAKindBackOnDoesNotReplayWhatHappened() {
        let store = IslandStore()
        store.setMutedKinds([.copied])
        store.update(input: IslandInput(), now: now)
        var input = IslandInput()
        input.clipboardEntry = IslandFixtures.clipboard()
        store.update(input: input, now: now)

        store.setMutedKinds([])
        store.update(input: input, now: now.addingTimeInterval(1))

        #expect(store.queue.events.isEmpty)
    }

    @Test func aMutedDropShowsNothing() {
        let store = IslandStore()
        store.setMutedKinds([.shelfDrop])

        store.showShelfDrop(count: 2, now: now)

        #expect(store.queue.events.isEmpty)
    }

    @Test func passingEventsFollowTheChosenDuration() {
        let store = IslandStore()
        store.transientDuration = IslandEventDuration.long.seconds
        store.update(input: IslandInput(), now: now)
        var input = IslandInput()
        input.clipboardEntry = IslandFixtures.clipboard()

        store.update(input: input, now: now)
        store.showShelfDrop(count: 1, now: now)

        let end = now.addingTimeInterval(IslandEventDuration.long.seconds)
        #expect(store.queue.events.count == 2)
        #expect(store.queue.events.allSatisfy { $0.expires == end })
    }

    // MARK: Listeners

    @Test func everythingOnRunsEveryListener() {
        let needs = IslandSettings().feedNeeds

        #expect(needs.outputDevice && needs.soundLevels && needs.brightness && needs.headphoneBatteries)
        #expect(needs.downloads && needs.builds && needs.focus)
    }

    @Test func anIslandTurnedOffRunsNothing() {
        var settings = IslandSettings()
        settings.isEnabled = false

        #expect(settings.feedNeeds == .none)
        let none = IslandFeedNeeds.none
        #expect(!none.outputDevice && !none.soundLevels && !none.brightness && !none.headphoneBatteries)
        #expect(!none.downloads && !none.builds && !none.focus)
    }

    @Test func volumeOffStopsTheLevelListenersButKeepsTheOutputForHeadphones() {
        let needs = IslandFeedNeeds(allowing: IslandMutedKinds([.volume]))

        #expect(!needs.soundLevels)
        #expect(!needs.brightness)
        #expect(needs.outputDevice)
        #expect(needs.headphoneBatteries)
    }

    @Test func headphonesOffStopsTheBatteryReadsOnly() {
        let needs = IslandFeedNeeds(allowing: IslandMutedKinds([.airPods]))

        #expect(!needs.headphoneBatteries)
        #expect(needs.outputDevice && needs.soundLevels && needs.brightness)
    }

    @Test func volumeAndHeadphonesOffStopsAllSoundWork() {
        let needs = IslandFeedNeeds(allowing: IslandMutedKinds([.volume, .airPods]))

        #expect(!needs.outputDevice && !needs.soundLevels && !needs.brightness && !needs.headphoneBatteries)
        #expect(needs.downloads && needs.builds && needs.focus)
    }

    @Test func downloadsBuildsAndFocusStopWithTheirKinds() {
        let needs = IslandFeedNeeds(allowing: IslandMutedKinds([.downloads, .build, .focus]))

        #expect(!needs.downloads && !needs.builds && !needs.focus)
        #expect(needs.outputDevice)
    }
}
