import Foundation
@testable import NetGuardCore
import Testing

@MainActor
private func listCoordinator(_ configuration: GuardSettings) -> (GuardCoordinator, RecordingSink) {
    let sink = RecordingSink()
    let coordinator = GuardCoordinator(
        settings: configuration, checker: ScriptedChecker(["DE"]), sink: sink, clock: TestClock(), now: { Date() }
    )
    return (coordinator, sink)
}

@MainActor
struct GuardCoordinatorListProblemTests {
    private func listSettings() -> GuardSettings {
        var configuration = GuardSettings()
        configuration.allowedCountries = ["DE"]
        configuration.rulesText = "geosite:example"
        return configuration
    }

    @Test func missingListSetsTheFlag() async {
        let (coordinator, sink) = listCoordinator(listSettings())
        coordinator.handle(.started)
        coordinator.setListRules(["geosite:example": []], problems: true)
        await coordinator.settle()
        #expect(sink.snapshots.last?.rulesHaveProblems == true)
        coordinator.setListRules(["geosite:example": ["domain:a.test"]], problems: false)
        await coordinator.settle()
        #expect(sink.snapshots.last?.rulesHaveProblems == false)
        #expect(sink.snapshots.last?.rules == ["domain:a.test"])
    }

    /// What the filter does with the snapshot, in a country that is not allowed.
    @Test(arguments: [true, false])
    func missingListPausesEverySite(told: Bool) async throws {
        var configuration = listSettings()
        configuration.rulesText = "domain:own.test\ngeosite:example"
        let sink = RecordingSink()
        let coordinator = GuardCoordinator(
            settings: configuration, checker: ScriptedChecker(["US"]), sink: sink, clock: TestClock(), now: { Date() }
        )
        coordinator.handle(.started)
        // Told by the store, or never handed the list at all.
        if told {
            coordinator.setListRules(["geosite:example": []], problems: true, incomplete: true)
        }
        #expect(await coordinator.checkNow())
        await coordinator.settle()
        func decision(_ host: String) throws -> FlowDecision {
            let now = Date()
            return try FlowDecider(snapshot: #require(sink.snapshots.last)).decide(
                FlowInfo(host: host, remoteIP: "203.0.113.5", remotePort: 443), now: now, appLastSeen: now
            )
        }
        #expect(try decision("in-the-missing-list.test") == .drop)
        #expect(try decision("own.test") == .drop)
        #expect(coordinator.holdsAllForMissingList)
        #expect(sink.snapshots.last?.rulesHaveProblems == true)

        coordinator.setListRules(["geosite:example": ["domain:listed.test"]])
        await coordinator.settle()
        #expect(try decision("other.test") == .inspect)
        #expect(try decision("listed.test") == .drop)
        #expect(!coordinator.holdsAllForMissingList)
    }

    /// An allowed country pauses nothing, so the missing list can still be downloaded.
    @Test func missingListPausesNothingInAnAllowedCountry() async throws {
        let (coordinator, sink) = listCoordinator(listSettings())
        coordinator.handle(.started)
        coordinator.setListRules(["geosite:example": []], problems: true, incomplete: true)
        #expect(await coordinator.checkNow())
        await coordinator.settle()
        let now = Date()
        let decider = try FlowDecider(snapshot: #require(sink.snapshots.last))
        let flow = FlowInfo(host: "lists.test", remoteIP: "203.0.113.5", remotePort: 443)
        #expect(decider.decide(flow, now: now, appLastSeen: now) == .inspect)
    }

    @Test func switchingLoadedListsPublishesOneCompletePolicy() async throws {
        var settings = listSettings()
        let sink = RecordingSink()
        let coordinator = GuardCoordinator(
            settings: settings, checker: ScriptedChecker(["US"]), sink: sink, clock: TestClock()
        )
        coordinator.setListRules(["geosite:example": ["domain:a.test"]])
        coordinator.handle(.started)
        #expect(await coordinator.checkNow())
        await coordinator.settle()
        let count = sink.snapshots.count
        settings.rulesText = "geosite:other"
        coordinator.updateSettings(settings, listRules: ["geosite:other": ["domain:b.test"]])
        await coordinator.settle()
        let published = Array(sink.snapshots.dropFirst(count))
        #expect(published.count == 1)
        #expect(published.allSatisfy { !($0.mode == .allowOnlyListed && $0.rules.isEmpty) })
        #expect(try #require(published.last).rules == ["domain:b.test"])
    }

    @Test func unusableUpstreamRegexSetsTheFlag() async {
        let (coordinator, sink) = listCoordinator(listSettings())
        coordinator.handle(.started)
        // Go syntax that the system regex engine rejects, and a pattern with a repeated group.
        coordinator.setListRules(["geosite:example": ["domain:a.test", "regexp:(?P<x>a)", "regexp:(a+)+b"]])
        await coordinator.settle()
        #expect(sink.snapshots.last?.rulesHaveProblems == true)
    }

    /// Each refused list line is reported with its list, its line and why.
    @Test func refusedListLinesAreNamed() async {
        let (coordinator, _) = listCoordinator(listSettings())
        coordinator.handle(.started)
        coordinator.setListRules(["geosite:example": ["domain:a.test", "regexp:(?P<x>a)", "regexp:a|"]])
        await coordinator.settle()
        #expect(coordinator.listIssues == [
            ListRuleIssue(list: "geosite:example", line: 2, text: "regexp:(?P<x>a)", kind: .invalidRegex),
            ListRuleIssue(list: "geosite:example", line: 3, text: "regexp:a|", kind: .regexMatchesEverything),
        ])
        coordinator.setListRules(["geosite:example": ["domain:a.test"]])
        await coordinator.settle()
        #expect(coordinator.listIssues.isEmpty)
    }

    /// The user's own regular expressions use the per-host budget first; list lines beyond it are refused
    /// and named, wherever the list line sits in the user's text.
    @Test func userRulesComeBeforeListLinesInTheBudget() async throws {
        let heavy = "regexp:" + String(repeating: "(a|a)", count: 8) + "b"
        let steps = try #require(RegexSafety.steps(of: String(heavy.dropFirst(7)) + "\\.u0"))
        let fit = Int(RegexSafety.maxTotalSteps / steps)
        var configuration = listSettings()
        configuration.rulesText = "geosite:example\n" + (0 ..< fit).map { heavy + "\\.u\($0)" }.joined(separator: "\n")
        let (coordinator, sink) = listCoordinator(configuration)
        coordinator.handle(.started)
        coordinator.setListRules(["geosite:example": ["domain:a.test", heavy + "\\.list"]])
        await coordinator.settle()
        #expect(
            RuleSet.parse(configuration.rulesText).issues.isEmpty,
            "\(RuleSet.parse(configuration.rulesText).issues) \(fit)"
        )
        #expect(coordinator.listIssues.map(\.line) == [2])
        #expect(coordinator.listIssues.map(\.kind) == [.regexBudgetExceeded])
        #expect(sink.snapshots.last?.rules.first == heavy + "\\.u0")
    }
}
