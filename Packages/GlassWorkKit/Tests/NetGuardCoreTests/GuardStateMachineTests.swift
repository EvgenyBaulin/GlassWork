import Foundation
@testable import NetGuardCore
import Testing

private let start = Date(timeIntervalSince1970: 1000)

private func settings(_ edit: (inout GuardSettings) -> Void = { _ in }) -> GuardSettings {
    var configuration = GuardSettings()
    configuration.allowedCountries = ["NL", "DE"]
    edit(&configuration)
    return configuration
}

/// Machine that has been started and has seen one good check (.allowed).
private func allowedMachine(_ edit: (inout GuardSettings) -> Void = { _ in }) -> GuardStateMachine {
    var machine = GuardStateMachine(settings: settings(edit))
    _ = machine.handle(.started, now: start)
    _ = machine.handle(.checkCompleted(country: "NL"), now: start)
    return machine
}

private func blockedMachine() -> GuardStateMachine {
    var machine = allowedMachine()
    _ = machine.handle(.checkCompleted(country: "RU"), now: start)
    _ = machine.handle(.checkCompleted(country: "RU"), now: start)
    return machine
}

struct GuardStateMachineTests {
    @Test func offWhenNoCountries() {
        var machine = GuardStateMachine(settings: GuardSettings())
        #expect(machine.state == .off)
        #expect(!machine.trafficBlocked)
        #expect(machine.handle(.started, now: start) == [])
        #expect(machine.state == .off)
        #expect(machine.handle(.networkChanged, now: start) == [])
        #expect(!machine.trafficBlocked)
        var configuration = settings(); configuration.protectionEnabled = false
        #expect(GuardStateMachine(settings: configuration).state == .off)
    }

    @Test func startedChecksAndBlocksUnderStrict() {
        var machine = GuardStateMachine(settings: settings())
        #expect(machine.handle(.started, now: start) == [.checkNow])
        #expect(machine.state == .checking)
        #expect(machine.trafficBlocked)
    }

    @Test func firstGoodCheckAllows() {
        var machine = GuardStateMachine(settings: settings())
        _ = machine.handle(.started, now: start)
        let effects = machine.handle(.checkCompleted(country: "nl"), now: start + 5)
        #expect(machine.state == .allowed)
        #expect(!machine.trafficBlocked)
        #expect(machine.lastGoodCheckAt == start + 5)
        #expect(effects == [.scheduleCheck(after: .seconds(30))])
    }

    @Test func firstBadCheckPausesAtOnce() {
        var machine = allowedMachine()
        let effects = machine.handle(.checkCompleted(country: "RU"), now: start)
        #expect(machine.state == .blocked(.countryNotAllowed))
        #expect(machine.trafficBlocked)
        #expect(effects == [.scheduleCheck(after: .seconds(5))])
    }

    @Test func firstUnknownCheckPausesAtOnce() {
        var machine = allowedMachine()
        _ = machine.handle(.checkCompleted(country: nil), now: start)
        #expect(machine.state == .blocked(.countryUnknown))
    }

    @Test func liftingThePauseIsConfirmedQuickly() {
        var machine = blockedMachine()
        #expect(machine.handle(.checkCompleted(country: "NL"), now: start) == [.scheduleCheck(after: .seconds(2))])
        #expect(machine.state == .blocked(.countryNotAllowed))
    }

    @Test func twoGoodChecksUnblock() {
        var machine = blockedMachine()
        _ = machine.handle(.checkCompleted(country: "NL"), now: start)
        #expect(machine.state == .blocked(.countryNotAllowed))
        _ = machine.handle(.checkCompleted(country: "DE"), now: start)
        #expect(machine.state == .allowed)
    }

    @Test func badCheckBetweenGoodsResetsUnblockCounter() {
        var machine = blockedMachine()
        _ = machine.handle(.checkCompleted(country: "NL"), now: start)
        _ = machine.handle(.checkCompleted(country: "RU"), now: start)
        _ = machine.handle(.checkCompleted(country: "NL"), now: start)
        #expect(machine.state == .blocked(.countryNotAllowed))
    }

    @Test func unknownBlocksWhenEnabled() {
        var machine = allowedMachine()
        _ = machine.handle(.checkCompleted(country: nil), now: start)
        _ = machine.handle(.checkCompleted(country: nil), now: start)
        #expect(machine.state == .blocked(.countryUnknown))
    }

    @Test func unknownIgnoredWhenDisabled() {
        var machine = allowedMachine { $0.blockWhenUnknown = false }
        _ = machine.handle(.checkCompleted(country: nil), now: start)
        _ = machine.handle(.checkCompleted(country: nil), now: start)
        #expect(machine.state == .allowed)
        _ = machine.handle(.checkCompleted(country: "RU"), now: start)
        #expect(machine.state == .blocked(.countryNotAllowed))
    }

    @Test func strictModeBlocksWhileChecking() {
        var machine = allowedMachine()
        let effects = machine.handle(.networkChanged, now: start)
        #expect(effects == [.checkNow])
        #expect(machine.state == .checking)
        #expect(machine.trafficBlocked)
        #expect(machine.snapshot(revision: 1, exemptHosts: []).reason == .strictAfterNetworkChange)
    }

    @Test func nonStrictPassesWhileChecking() {
        var machine = allowedMachine { $0.strictMode = false }
        _ = machine.handle(.didWake, now: start)
        #expect(machine.state == .checking)
        #expect(!machine.trafficBlocked)
        #expect(machine.snapshot(revision: 1, exemptHosts: []).reason == nil)
    }

    @Test func networkChangeWhileBlockedStaysBlocked() {
        var machine = blockedMachine()
        #expect(machine.handle(.networkChanged, now: start) == [.checkNow])
        #expect(machine.state == .blocked(.countryNotAllowed))
    }

    @Test func tunnelLostBlocksImmediately() {
        var machine = allowedMachine()
        let effects = machine.handle(.tunnelLost, now: start)
        #expect(machine.state == .blocked(.tunnelLost))
        #expect(effects == [.checkNow])
        // normal hysteresis unblocks it
        _ = machine.handle(.checkCompleted(country: "NL"), now: start)
        _ = machine.handle(.checkCompleted(country: "NL"), now: start)
        #expect(machine.state == .allowed)
    }

    @Test func reasonUpdatesToLatestInstantTrigger() {
        var machine = blockedMachine()
        _ = machine.handle(.tunnelLost, now: start)
        #expect(machine.state == .blocked(.tunnelLost))
        _ = machine.handle(.checkCompleted(country: "RU"), now: start)
        #expect(machine.state == .blocked(.tunnelLost))
    }

    @Test func proxyRecoveredNeedsGoodChecks() {
        var machine = allowedMachine()
        _ = machine.handle(.proxyDown, now: start)
        #expect(machine.state == .blocked(.proxyDown))
        _ = machine.handle(.checkCompleted(country: "NL"), now: start)
        _ = machine.handle(.checkCompleted(country: "NL"), now: start)
        #expect(machine.handle(.proxyRecovered, now: start) == [.checkNow])
        #expect(machine.state == .blocked(.proxyDown))
        _ = machine.handle(.checkCompleted(country: "NL"), now: start)
        #expect(machine.state == .blocked(.proxyDown))
        _ = machine.handle(.checkCompleted(country: "NL"), now: start)
        #expect(machine.state == .allowed)
    }

    @Test func proxyStillDownKeepsBlocked() {
        var machine = allowedMachine()
        _ = machine.handle(.proxyDown, now: start)
        for _ in 0 ..< 5 {
            _ = machine.handle(.checkCompleted(country: "NL"), now: start)
        }
        #expect(machine.state == .blocked(.proxyDown))
    }

    @Test func tunnelLostWhileProxyDownNeedsRecovery() {
        var machine = allowedMachine()
        _ = machine.handle(.proxyDown, now: start)
        _ = machine.handle(.tunnelLost, now: start)
        for _ in 0 ..< 3 {
            _ = machine.handle(.checkCompleted(country: "NL"), now: start)
        }
        #expect(machine.state == .blocked(.tunnelLost))
        _ = machine.handle(.proxyRecovered, now: start)
        _ = machine.handle(.checkCompleted(country: "NL"), now: start)
        _ = machine.handle(.checkCompleted(country: "NL"), now: start)
        #expect(machine.state == .allowed)
    }

    @Test func proxyDownSurvivesProtectionToggle() {
        var machine = allowedMachine()
        _ = machine.handle(.proxyDown, now: start)
        var off = settings(); off.protectionEnabled = false
        _ = machine.handle(.settingsChanged(off), now: start)
        #expect(machine.state == .off)
        #expect(machine.handle(.settingsChanged(settings()), now: start) == [.checkNow])
        #expect(machine.state == .blocked(.proxyDown))
        for _ in 0 ..< 3 {
            _ = machine.handle(.checkCompleted(country: "NL"), now: start)
        }
        #expect(machine.state == .blocked(.proxyDown))
    }

    @Test func proxyDownWhileOffBlocksOnEnable() {
        var machine = GuardStateMachine(settings: settings())
        #expect(machine.handle(.proxyDown, now: start) == [])
        #expect(machine.state == .off)
        #expect(machine.handle(.started, now: start) == [.checkNow])
        #expect(machine.state == .blocked(.proxyDown))
        _ = machine.handle(.proxyRecovered, now: start)
        _ = machine.handle(.checkCompleted(country: "NL"), now: start)
        _ = machine.handle(.checkCompleted(country: "NL"), now: start)
        #expect(machine.state == .allowed)
    }

    @Test func allowedListChangeTriggersCheck() {
        var machine = allowedMachine()
        var configuration = settings(); configuration.allowedCountries = ["DE"]
        #expect(machine.handle(.settingsChanged(configuration), now: start) == [.checkNow])
    }

    @Test func unrelatedSettingChangeNoCheck() {
        var machine = allowedMachine()
        var configuration = settings(); configuration.hideIP = true
        #expect(machine.handle(.settingsChanged(configuration), now: start) == [])
    }

    @Test func networkChangeWhileBlockedNeedsHysteresis() {
        var machine = blockedMachine()
        _ = machine.handle(.networkChanged, now: start)
        _ = machine.handle(.checkCompleted(country: "NL"), now: start)
        #expect(machine.state == .blocked(.countryNotAllowed))
        _ = machine.handle(.checkCompleted(country: "NL"), now: start)
        #expect(machine.state == .allowed)
    }

    @Test func firstBadCheckWhileCheckingPauses() {
        var machine = GuardStateMachine(settings: settings())
        _ = machine.handle(.started, now: start)
        let effects = machine.handle(.checkCompleted(country: "RU"), now: start)
        #expect(machine.state == .blocked(.countryNotAllowed))
        #expect(effects == [.scheduleCheck(after: .seconds(5))])
    }

    @Test func nonStrictStartIsPausedUntilFirstGoodCheck() {
        var machine = GuardStateMachine(settings: settings { $0.strictMode = false })
        _ = machine.handle(.started, now: start)
        #expect(machine.state == .checking)
        #expect(machine.trafficBlocked)
        #expect(machine.snapshot(revision: 1, exemptHosts: []).blocked)
        _ = machine.handle(.checkCompleted(country: "NL"), now: start)
        #expect(!machine.trafficBlocked)
        // Later network changes follow the non-strict setting again.
        _ = machine.handle(.networkChanged, now: start)
        #expect(!machine.trafficBlocked)
    }

    @Test func turningProtectionOnAgainStartsPaused() {
        var machine = blockedMachine()
        var off = settings { $0.strictMode = false }
        off.protectionEnabled = false
        _ = machine.handle(.settingsChanged(off), now: start)
        #expect(machine.state == .off)
        _ = machine.handle(.settingsChanged(settings { $0.strictMode = false }), now: start)
        #expect(machine.trafficBlocked)
    }

    @Test func unreadableSettingsPauseEverything() {
        var machine = GuardStateMachine(settings: .unreadableFile)
        #expect(machine.handle(.started, now: start) == [.checkNow])
        #expect(machine.state == .blocked(.settingsUnreadable))
        _ = machine.handle(.checkCompleted(country: "NL"), now: start)
        _ = machine.handle(.checkCompleted(country: "NL"), now: start)
        #expect(machine.state == .blocked(.settingsUnreadable))
        let snap = machine.snapshot(revision: 1, exemptHosts: [])
        #expect(snap.enabled && snap.blocked)
        #expect(snap.mode == .allowOnlyListed)
        #expect(snap.rules.isEmpty)
        #expect(snap.appAbsentPolicy == .block)
        // An edit replaces the file; normal operation resumes.
        _ = machine.handle(.settingsChanged(settings()), now: start)
        #expect(machine.state != .blocked(.settingsUnreadable))
    }

    @Test func rulesProblemsAreCarried() {
        var machine = allowedMachine { $0.rulesText = "domain:a.com" }
        #expect(!machine.snapshot(revision: 1, exemptHosts: []).rulesHaveProblems)
        _ = machine.handle(.settingsChanged(settings { $0.rulesText = "domain:a.com\nbogus:x" }), now: start)
        #expect(machine.rulesHaveProblems)
        #expect(machine.snapshot(revision: 1, exemptHosts: []).rulesHaveProblems)
    }

    @Test func intervalsByState() {
        var machine = allowedMachine { $0.intervalAllowed = 40; $0.intervalBlocked = 7 }
        #expect(machine.handle(.checkCompleted(country: "NL"), now: start) == [.scheduleCheck(after: .seconds(40))])
        _ = machine.handle(.checkCompleted(country: "RU"), now: start)
        #expect(machine.handle(.checkCompleted(country: "RU"), now: start) == [.scheduleCheck(after: .seconds(7))])
    }

    @Test func clampsBadValues() {
        var machine = allowedMachine { $0.badChecksToBlock = 0; $0.intervalBlocked = 0; $0.quickConfirmDelay = -3 }
        let effects = machine.handle(.checkCompleted(country: "RU"), now: start)
        #expect(machine.state == .blocked(.countryNotAllowed))
        #expect(effects == [.scheduleCheck(after: .seconds(1))])
    }

    @Test func settingsChangedTransitions() {
        var machine = allowedMachine()
        var configuration = settings(); configuration.allowedCountries = []
        #expect(machine.handle(.settingsChanged(configuration), now: start) == [])
        #expect(machine.state == .off)
        #expect(!machine.trafficBlocked)
        #expect(machine.handle(.settingsChanged(settings()), now: start) == [.checkNow])
        #expect(machine.state == .checking)
        var updatedConfiguration = settings(); updatedConfiguration.intervalAllowed = 99
        #expect(machine.handle(.settingsChanged(updatedConfiguration), now: start) == [])
        #expect(machine.state == .checking)
    }

    @Test func snapshotCarriesFields() {
        var machine = blockedMachine()
        _ = machine.handle(.checkCompleted(country: "NL"), now: start + 9)
        let configuration = settings {
            $0.rulesText = "domain:a.com\n\ndomain:b.com"; $0.freshnessSeconds = 45; $0.mode = .allowOnlyListed; $0
                .appAbsentPolicy = .keepLast
        }
        _ = machine.handle(.settingsChanged(configuration), now: start)
        let snap = machine.snapshot(revision: 7, exemptHosts: ["x.test"])
        #expect(snap.revision == 7)
        #expect(snap.enabled)
        #expect(snap.blocked)
        #expect(snap.reason == .countryNotAllowed)
        #expect(snap.mode == .allowOnlyListed)
        #expect(snap.rules == ["domain:a.com", "domain:b.com"])
        #expect(snap.exemptHosts == ["x.test"])
        #expect(snap.lastGoodCheckAt == start + 9)
        #expect(snap.freshnessSeconds == 45)
        #expect(snap.appAbsentPolicy == .keepLast)
    }
}
