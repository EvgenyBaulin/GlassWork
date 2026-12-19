import Foundation
@testable import GlassWorkCore
import Testing

struct HiddenBarPeekTests {
    private let start = Date(timeIntervalSince1970: 100_000)

    private func settings(
        battery: Bool = false,
        vpn: Bool = false,
        events: Bool = false,
        items: Bool = false,
        seconds: Int = 10
    ) -> HidingSettings {
        var settings = HidingSettings()
        settings.isEnabled = true
        settings.autoHideSeconds = seconds
        settings.peeksOnBattery = battery
        settings.peeksOnVPN = vpn
        settings.peeksBeforeEvents = events
        settings.peeksOnItemChange = items
        return settings
    }

    private func event(_ id: String, inMinutes minutes: Double, allDay: Bool = false, declined: Bool = false)
        -> AgendaEvent
    {
        let begins = start.addingTimeInterval(minutes * 60)
        return AgendaEvent(
            id: id, title: id, start: begins, end: begins.addingTimeInterval(1800), isAllDay: allDay,
            isDeclined: declined
        )
    }

    // MARK: Battery and VPN

    @Test func unpluggingShowsTheItemsOnce() {
        var watch = HiddenBarPeekWatch()
        let options = settings(battery: true)
        #expect(watch.update(.init(isOnBattery: false), settings: options, now: start).isEmpty)
        #expect(watch.update(.init(isOnBattery: true), settings: options, now: start) == [.unplugged])
        #expect(watch.update(.init(isOnBattery: true), settings: options, now: start).isEmpty)
    }

    /// Launched on battery: nothing was seen to change.
    @Test func theFirstReadingOnlySetsTheStart() {
        var watch = HiddenBarPeekWatch()
        #expect(watch.update(.init(isOnBattery: true), settings: settings(battery: true), now: start).isEmpty)
    }

    @Test func anUnknownReadingKeepsTheLastKnownState() {
        var watch = HiddenBarPeekWatch()
        let options = settings(battery: true)
        _ = watch.update(.init(isOnBattery: false), settings: options, now: start)
        _ = watch.update(.init(isOnBattery: nil), settings: options, now: start)
        #expect(watch.update(.init(isOnBattery: true), settings: options, now: start) == [.unplugged])
    }

    @Test func optionsThatAreOffShowNothing() {
        var watch = HiddenBarPeekWatch()
        let options = settings()
        _ = watch.update(.init(isOnBattery: false, isVPNConnected: false), settings: options, now: start)
        #expect(watch.update(.init(isOnBattery: true, isVPNConnected: true), settings: options, now: start).isEmpty)
    }

    /// Turned on while unplugged, the option waits for the next time the charger is pulled.
    @Test func turningAnOptionOnStartsAfresh() {
        var watch = HiddenBarPeekWatch()
        _ = watch.update(.init(isOnBattery: false), settings: settings(), now: start)
        #expect(watch.update(.init(isOnBattery: true), settings: settings(battery: true), now: start).isEmpty)
    }

    @Test func aVPNConnectingShowsTheItems() {
        var watch = HiddenBarPeekWatch()
        let options = settings(vpn: true)
        _ = watch.update(.init(isVPNConnected: false), settings: options, now: start)
        #expect(watch.update(.init(isVPNConnected: true), settings: options, now: start) == [.vpnConnected])
        #expect(watch.update(.init(isVPNConnected: false), settings: options, now: start).isEmpty)
    }

    @Test func hidingOffShowsNothing() {
        var watch = HiddenBarPeekWatch()
        var options = settings(battery: true)
        options.isEnabled = false
        _ = watch.update(.init(isOnBattery: false), settings: options, now: start)
        #expect(watch.update(.init(isOnBattery: true), settings: options, now: start).isEmpty)
    }

    // MARK: Calendar

    @Test func anEventShowsTheItemsTenMinutesBefore() {
        var watch = HiddenBarPeekWatch()
        let options = settings(events: true)
        let events = [event("standup", inMinutes: 15)]
        #expect(watch.update(.init(events: events), settings: options, now: start).isEmpty)
        #expect(watch.nextEventDue(events, settings: options, now: start) == start.addingTimeInterval(5 * 60))
        let due = start.addingTimeInterval(5 * 60)
        #expect(watch.update(.init(events: events), settings: options, now: due) == [.eventSoon])
        // Once per event.
        #expect(watch.update(.init(events: events), settings: options, now: due.addingTimeInterval(60)).isEmpty)
        #expect(watch.nextEventDue(events, settings: options, now: due) == nil)
    }

    @Test func aMovedEventShowsTheItemsAgain() {
        var watch = HiddenBarPeekWatch()
        let options = settings(events: true)
        _ = watch.update(.init(events: [event("review", inMinutes: 5)]), settings: options, now: start)
        let moved = [event("review", inMinutes: 8)]
        #expect(watch.update(.init(events: moved), settings: options, now: start) == [.eventSoon])
    }

    /// A reload of the calendar that leaves the event out for a moment does not show the items for it again.
    @Test func anEventMissingFromOneReadingIsNotShownTwice() {
        var watch = HiddenBarPeekWatch()
        let options = settings(events: true)
        let events = [event("standup", inMinutes: 5)]
        #expect(watch.update(.init(events: events), settings: options, now: start) == [.eventSoon])
        _ = watch.update(.init(events: []), settings: options, now: start.addingTimeInterval(30))
        #expect(watch.update(.init(events: events), settings: options, now: start.addingTimeInterval(60)).isEmpty)
    }

    @Test func allDayDeclinedAndStartedEventsDoNotCount() {
        var watch = HiddenBarPeekWatch()
        let events = [
            event("holiday", inMinutes: 5, allDay: true),
            event("skipped", inMinutes: 5, declined: true),
            event("running", inMinutes: -5),
        ]
        #expect(watch.update(.init(events: events), settings: settings(events: true), now: start).isEmpty)
        #expect(watch.nextEventDue(events, settings: settings(events: true), now: start) == nil)
    }

    // MARK: Items

    @Test func aSteadyItemThatChangesShowsTheItems() {
        var watch = HiddenBarPeekWatch()
        let options = settings(items: true)
        _ = watch.update(.init(hiddenLabels: ["mail|0": "No new mail"]), settings: options, now: start)
        let later = start.addingTimeInterval(180)
        #expect(watch.update(.init(hiddenLabels: ["mail|0": "2 new"]), settings: options, now: later) == [.itemChanged])
    }

    /// A time that moves on every minute is not news either.
    @Test func anItemThatChangesEveryMinuteIsIgnored() {
        var watch = HiddenBarPeekWatch()
        let options = settings(items: true)
        for minute in 0 ..< 10 {
            let now = start.addingTimeInterval(Double(minute) * 60)
            let reasons = watch.update(.init(hiddenLabels: ["clock|0": "12:0\(minute)"]), settings: options, now: now)
            #expect(reasons.isEmpty)
        }
    }

    /// A figure that changes at every reading is not news.
    @Test func anItemThatKeepsChangingIsIgnored() {
        var watch = HiddenBarPeekWatch()
        let options = settings(items: true)
        for step in 0 ..< 10 {
            let now = start.addingTimeInterval(Double(step) * 15)
            let reasons = watch.update(.init(hiddenLabels: ["cpu|0": "CPU \(step)%"]), settings: options, now: now)
            #expect(reasons.isEmpty)
        }
    }

    @Test func itemsThatComeAndGoAreNotChanges() {
        var watch = HiddenBarPeekWatch()
        let options = settings(items: true)
        _ = watch.update(.init(hiddenLabels: ["a|0": "A"]), settings: options, now: start)
        let later = start.addingTimeInterval(180)
        #expect(watch.update(.init(hiddenLabels: ["b|0": "B"]), settings: options, now: later).isEmpty)
        #expect(watch.update(.init(hiddenLabels: ["a|0": "A2"]), settings: options, now: later).isEmpty)
    }

    /// No reading of the menu bar keeps what was read before.
    @Test func noReadingKeepsTheLastTexts() {
        var watch = HiddenBarPeekWatch()
        let options = settings(items: true)
        _ = watch.update(.init(hiddenLabels: ["a|0": "A"]), settings: options, now: start)
        _ = watch.update(.init(), settings: options, now: start.addingTimeInterval(60))
        let later = start.addingTimeInterval(180)
        #expect(watch.update(.init(hiddenLabels: ["a|0": "B"]), settings: options, now: later) == [.itemChanged])
    }

    @Test func secondsFollowTheReason() {
        let options = settings(seconds: 15)
        #expect(HiddenBarPeekWatch.seconds(for: [], settings: options) == nil)
        #expect(HiddenBarPeekWatch.seconds(for: [.itemChanged], settings: options) == 5)
        #expect(HiddenBarPeekWatch.seconds(for: [.unplugged], settings: options) == 15)
        #expect(HiddenBarPeekWatch.seconds(for: [.itemChanged, .eventSoon], settings: settings(seconds: 3)) == 5)
    }
}

struct HiddenBarMachinePeekTests {
    private let start = Date(timeIntervalSince1970: 1000)

    private func machine(seconds: Int = 10) -> HiddenBarMachine {
        var settings = HidingSettings()
        settings.isEnabled = true
        settings.autoHideSeconds = seconds
        var machine = HiddenBarMachine()
        machine.configure(settings)
        return machine
    }

    @Test func aPeekShowsThenHidesAfterItsOwnTime() {
        var machine = machine(seconds: 30)
        machine.peek(seconds: 5, now: start)
        #expect(machine.phase == .revealed)
        #expect(machine.nextDeadline == start.addingTimeInterval(5))
        machine.tick(now: start.addingTimeInterval(5), commandHeld: false, pointerInZone: false)
        #expect(machine.isCollapsed)
    }

    /// Opened by the user for longer, the items do not hide sooner because of a peek.
    @Test func aPeekNeverShortensAnOpening() {
        var machine = machine(seconds: 30)
        machine.toggle(option: false, now: start)
        machine.peek(seconds: 5, now: start)
        #expect(machine.nextDeadline == start.addingTimeInterval(30))
        machine.peek(seconds: 60, now: start)
        #expect(machine.nextDeadline == start.addingTimeInterval(60))
    }

    @Test func aPeekDoesNothingWithHidingOff() {
        var machine = HiddenBarMachine()
        machine.peek(seconds: 5, now: start)
        #expect(machine.nextDeadline == nil)
        #expect(machine.layout == HiddenBarLayout(separator: .thin, alwaysHidden: nil))
    }
}

struct HidingOptionsDecodingTests {
    /// A file from before these options keeps them off and everything else as it was.
    @Test func missingOptionsAreOff() throws {
        let json = #"{"isEnabled": true, "autoHideSeconds": 20}"#
        let settings = try JSONDecoder().decode(HidingSettings.self, from: Data(json.utf8))
        #expect(settings.isEnabled)
        #expect(settings.autoHideSeconds == 20)
        #expect(!settings.showsHiddenCount)
        #expect(!settings.peeksOnBattery && !settings.peeksOnVPN && !settings.peeksBeforeEvents)
        #expect(!settings.peeksOnItemChange)
        #expect(!settings.peeks)
    }

    @Test func optionsSurviveARoundTrip() throws {
        var settings = HidingSettings()
        settings.showsHiddenCount = true
        settings.peeksOnBattery = true
        settings.peeksOnVPN = true
        settings.peeksBeforeEvents = true
        settings.peeksOnItemChange = true
        let decoded = try JSONDecoder().decode(HidingSettings.self, from: JSONEncoder().encode(settings))
        #expect(decoded == settings)
        #expect(decoded.peeks)
    }

    /// A hand edit with the wrong type loses only that option.
    @Test func aMistypedOptionFallsBackAlone() throws {
        let json = #"{"isEnabled": true, "showsHiddenCount": "yes", "peeksOnVPN": true}"#
        let settings = try JSONDecoder().decode(HidingSettings.self, from: Data(json.utf8))
        #expect(!settings.showsHiddenCount)
        #expect(settings.peeksOnVPN)
    }
}
