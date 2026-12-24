import Foundation
@testable import GlassWorkCore
import Testing

struct KeepAwakeTriggerTests {
    private let all = KeepAwakeTriggers(enabled: Set(KeepAwakeTrigger.allCases), apps: ["com.apple.dt.Xcode"])

    private func decide(
        _ triggers: KeepAwakeTriggers,
        _ conditions: KeepAwakeConditions,
        manual: Bool = false,
        batteryLow: Bool = false,
        automation: inout KeepAwakeAutomation
    ) -> KeepAwakeOutcome {
        automation.decide(triggers: triggers, conditions: conditions, isManualOn: manual, isBatteryLow: batteryLow)
    }

    private func decide(
        _ triggers: KeepAwakeTriggers,
        _ conditions: KeepAwakeConditions,
        manual: Bool = false,
        batteryLow: Bool = false
    ) -> KeepAwakeOutcome {
        var automation = KeepAwakeAutomation()
        return decide(triggers, conditions, manual: manual, batteryLow: batteryLow, automation: &automation)
    }

    @Test func everyTriggerIsOffByDefault() {
        let triggers = KeepAwakeTriggers(options: [:])
        #expect(triggers.enabled.isEmpty)
        #expect(triggers.isEmpty)
        let everything = KeepAwakeConditions(
            runningApps: ["com.apple.dt.Xcode": "Xcode"], isOnPower: true, isAgentRunning: true,
            isBuilding: true, isDownloading: true
        )
        #expect(decide(triggers, everything) == .off)
    }

    @Test func theOptionsTurnEachTriggerOn() {
        let options = [
            ItemOption.keepAwakeWhileApps: "true",
            ItemOption.keepAwakeOnPower: "true",
            ItemOption.keepAwakeWhileAgents: "true",
            ItemOption.keepAwakeWhileBuilding: "true",
            ItemOption.keepAwakeWhileDownloading: "true",
            "whileScheduled": "true",
            ItemOption.keepAwakeApps: "com.apple.dt.Xcode, com.apple.Safari,,com.apple.dt.Xcode",
            "someFutureKey": "kept",
        ]
        let triggers = KeepAwakeTriggers(options: options)
        #expect(triggers.enabled == Set(KeepAwakeTrigger.allCases))
        #expect(triggers.apps == ["com.apple.dt.Xcode", "com.apple.Safari"])
        #expect(KeepAwakeRule(options: options).triggers == triggers)
    }

    @Test func theAppListIsStoredWithCommasAndNeverEmpty() {
        #expect(KeepAwakeTriggers.stored(["a.b", "c.d", "a.b"]) == "a.b,c.d")
        #expect(KeepAwakeTriggers.stored([]) == nil)
        #expect(KeepAwakeTriggers.apps(from: nil).isEmpty)
    }

    @Test func theAppsSwitchWithoutAppsWatchesNothing() {
        #expect(KeepAwakeTriggers(enabled: [.apps]).isEmpty)
        #expect(!KeepAwakeTriggers(enabled: [.apps], apps: ["x"]).isEmpty)
        #expect(!KeepAwakeTriggers(enabled: [.power]).isEmpty)
    }

    @Test func aChosenAppThatRunsKeepsItOnAndIsNamed() {
        let triggers = KeepAwakeTriggers(enabled: [.apps], apps: ["com.other", "com.apple.dt.Xcode"])
        let running = KeepAwakeConditions(runningApps: ["com.apple.dt.Xcode": "Xcode", "com.apple.Safari": "Safari"])
        #expect(decide(triggers, running) == KeepAwakeOutcome(isOn: true, reason: .app("Xcode")))
        #expect(decide(triggers, KeepAwakeConditions(runningApps: ["com.apple.Safari": "Safari"])) == .off)
    }

    @Test func theFirstChosenAppIsNamed() {
        let triggers = KeepAwakeTriggers(enabled: [.apps], apps: ["b", "a"])
        let running = KeepAwakeConditions(runningApps: ["a": "Alpha", "b": "Beta"])
        #expect(triggers.holding(running) == .app("Beta"))
    }

    @Test func powerKeepsItOnOnlyWhileOnPower() {
        let triggers = KeepAwakeTriggers(enabled: [.power])
        #expect(decide(triggers, KeepAwakeConditions(isOnPower: true)) == KeepAwakeOutcome(isOn: true, reason: .power))
        #expect(decide(triggers, KeepAwakeConditions(isOnPower: false)) == .off)
    }

    @Test func aMacWithoutABatteryIsOnPower() {
        #expect(KeepAwakeConditions.isOnPower(nil))
        #expect(KeepAwakeConditions.isOnPower(battery(charge: 0.5, onAC: true)))
        #expect(!KeepAwakeConditions.isOnPower(battery(charge: 0.5, onAC: false)))
    }

    @Test func agentsKeepItOn() {
        let triggers = KeepAwakeTriggers(enabled: [.agents])
        let outcome = decide(triggers, KeepAwakeConditions(isAgentRunning: true))
        #expect(outcome == KeepAwakeOutcome(isOn: true, reason: .agents))
        #expect(decide(triggers, KeepAwakeConditions(isBuilding: true)) == .off)
    }

    @Test func aBuildKeepsItOn() {
        let triggers = KeepAwakeTriggers(enabled: [.building])
        #expect(decide(triggers, KeepAwakeConditions(isBuilding: true)) == KeepAwakeOutcome(
            isOn: true,
            reason: .building
        ))
        #expect(decide(triggers, KeepAwakeConditions(isAgentRunning: true)) == .off)
    }

    @Test func aDownloadKeepsItOn() {
        let triggers = KeepAwakeTriggers(enabled: [.downloads])
        let outcome = decide(triggers, KeepAwakeConditions(isDownloading: true))
        #expect(outcome == KeepAwakeOutcome(isOn: true, reason: .downloading))
    }

    @Test func theMostSpecificReasonWins() {
        let everything = KeepAwakeConditions(
            runningApps: ["com.apple.dt.Xcode": "Xcode"], isOnPower: true, isAgentRunning: true,
            isBuilding: true, isDownloading: true
        )
        #expect(all.holding(everything) == .app("Xcode"))
        var rest = everything
        rest.runningApps = [:]
        #expect(all.holding(rest) == .building)
        rest.isBuilding = false
        #expect(all.holding(rest) == .agents)
        rest.isAgentRunning = false
        #expect(all.holding(rest) == .downloading)
        rest.isDownloading = false
        #expect(all.holding(rest) == .power)
    }

    @Test func theUsersSwitchKeepsItOnWithoutAReason() {
        #expect(decide(KeepAwakeTriggers(), KeepAwakeConditions(), manual: true) == KeepAwakeOutcome(
            isOn: true,
            reason: nil
        ))
        let building = KeepAwakeConditions(isBuilding: true)
        #expect(decide(all, building, manual: true).reason == nil)
    }

    @Test func turningItOffByHandHoldsUntilEveryConditionHasEnded() {
        var automation = KeepAwakeAutomation()
        let building = KeepAwakeConditions(isBuilding: true)
        let both = KeepAwakeConditions(isAgentRunning: true, isBuilding: true)
        let before = decide(all, building, automation: &automation)
        automation.turnedOffByHand(triggers: all, conditions: building)
        let held = automation.isHeldOff
        let stillBuilding = decide(all, building, automation: &automation)
        // Another condition starting does not end the hold: one has held all along.
        let anotherStarts = decide(all, both, automation: &automation)
        let allEnded = decide(all, KeepAwakeConditions(), automation: &automation)
        let released = !automation.isHeldOff
        let nextBuild = decide(all, building, automation: &automation)

        #expect(before == KeepAwakeOutcome(isOn: true, reason: .building))
        #expect(held)
        #expect(stillBuilding == .off)
        #expect(anotherStarts == .off)
        #expect(allEnded == .off)
        #expect(released)
        #expect(nextBuild == KeepAwakeOutcome(isOn: true, reason: .building))
    }

    @Test func turningItOffWithNothingHoldingDoesNotHold() {
        var automation = KeepAwakeAutomation()
        automation.turnedOffByHand(triggers: all, conditions: KeepAwakeConditions())
        #expect(!automation.isHeldOff)
    }

    @Test func theUsersSwitchStillWorksWhileHeldOff() {
        var automation = KeepAwakeAutomation()
        let building = KeepAwakeConditions(isBuilding: true)
        automation.turnedOffByHand(triggers: all, conditions: building)
        let outcome = decide(all, building, manual: true, automation: &automation)
        #expect(outcome == KeepAwakeOutcome(isOn: true, reason: nil))
    }

    @Test func aLowBatteryTurnsItOffWhateverTheReason() {
        let building = KeepAwakeConditions(isBuilding: true)
        #expect(decide(all, building, batteryLow: true) == .off)
        #expect(decide(all, building, manual: true, batteryLow: true) == .off)
    }

    @Test func theBatteryFloorCountsOnlyOnBattery() {
        var rule = KeepAwakeRule()
        rule.batteryFloor = 20
        #expect(rule.isBatteryLow(battery(charge: 0.1, onAC: false)))
        #expect(!rule.isBatteryLow(battery(charge: 0.1, onAC: true)))
        #expect(!rule.isBatteryLow(battery(charge: 0.5, onAC: false)))
        #expect(!rule.isBatteryLow(nil))
        rule.batteryFloor = 0
        #expect(!rule.isBatteryLow(battery(charge: 0.01, onAC: false)))
    }

    @Test func aSightingLastsOneMoreScan() {
        var sighting = RecentSighting()
        let seen = [false, true, false, false].map { sighting.update($0) }
        #expect(seen == [false, true, true, false])
    }

    @Test func onlyAPartialFileWrittenWithinAMinuteIsADownload() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let fresh = now.addingTimeInterval(-10)
        let stale = now.addingTimeInterval(-600)
        #expect(DownloadsFolder.isDownloading([("film.mp4.crdownload", fresh)], at: now))
        #expect(DownloadsFolder.isDownloading([("disk.dmg.download", fresh)], at: now))
        #expect(!DownloadsFolder.isDownloading([("film.mp4.crdownload", stale)], at: now))
        #expect(!DownloadsFolder.isDownloading([("film.mp4", fresh)], at: now))
        #expect(!DownloadsFolder.isDownloading([("film.mp4.part", nil)], at: now))
        #expect(!DownloadsFolder.isDownloading([], at: now))
    }

    private func battery(charge: Double, onAC: Bool) -> BatterySample {
        BatterySample(charge: charge, isCharging: false, isOnAC: onAC, minutesRemaining: nil)
    }
}
