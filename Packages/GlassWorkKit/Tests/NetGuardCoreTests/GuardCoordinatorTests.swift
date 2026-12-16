import Foundation
@testable import NetGuardCore
import Synchronization
import Testing

// MARK: - Test doubles

/// Manual clock: sleepers resume only when `advance(by:)` passes their deadline.
final class TestClock: Clock, @unchecked Sendable {
    struct Instant: InstantProtocol {
        var offset: Duration
        func advanced(by duration: Duration) -> Instant {
            Instant(offset: offset + duration)
        }

        func duration(to other: Instant) -> Duration {
            other.offset - offset
        }

        static func < (lhs: Instant, rhs: Instant) -> Bool {
            lhs.offset < rhs.offset
        }
    }

    private struct Sleeper {
        let id: UInt64
        let deadline: Instant
        let continuation: CheckedContinuation<Void, any Error>
    }

    private struct State {
        var now = Instant(offset: .zero)
        var nextID: UInt64 = 0
        var sleepers: [Sleeper] = []
        var cancelled: Set<UInt64> = []
    }

    private let state = Mutex(State())

    var now: Instant {
        state.withLock { $0.now }
    }

    var minimumResolution: Duration {
        .zero
    }

    var sleeperCount: Int {
        state.withLock { $0.sleepers.count }
    }

    func sleep(until deadline: Instant, tolerance _: Duration?) async throws {
        let id = state.withLock { clockState -> UInt64 in clockState.nextID += 1; return clockState.nextID }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                let action: Result<Void, any Error>? = state.withLock { clockState in
                    if clockState.cancelled.remove(id) != nil {
                        return .failure(CancellationError())
                    }
                    if deadline <= clockState.now {
                        return .success(())
                    }
                    clockState.sleepers.append(Sleeper(id: id, deadline: deadline, continuation: continuation))
                    return nil
                }
                if let action {
                    continuation.resume(with: action)
                }
            }
        } onCancel: {
            let continuation = state.withLock { clockState -> CheckedContinuation<Void, any Error>? in
                if let i = clockState.sleepers
                    .firstIndex(where: { $0.id == id })
                {
                    return clockState.sleepers.remove(at: i).continuation
                }
                clockState.cancelled.insert(id)
                return nil
            }
            continuation?.resume(throwing: CancellationError())
        }
    }

    func advance(by duration: Duration) {
        let due = state.withLock { clockState -> [Sleeper] in
            clockState.now = clockState.now.advanced(by: duration)
            let due = clockState.sleepers.filter { $0.deadline <= clockState.now }
            clockState.sleepers.removeAll { $0.deadline <= clockState.now }
            return due
        }
        for sleeper in due {
            sleeper.continuation.resume()
        }
    }
}

/// Answers immediately with scripted countries; the last one repeats.
final class ScriptedChecker: CountryChecking {
    private let script: Mutex<(countries: [String?], calls: Int)>
    init(_ countries: [String?]) {
        script = Mutex((countries, 0))
    }

    var calls: Int {
        script.withLock { $0.calls }
    }

    func check() async -> CountryResult {
        let country = script.withLock { scriptState -> String? in
            defer { scriptState.calls += 1 }
            return scriptState.countries.isEmpty ? nil : scriptState.countries[min(
                scriptState.calls,
                scriptState.countries.count - 1
            )]
        }
        return CountryResult(country: country, address: nil, outcomes: [])
    }
}

/// Slow checker: each call waits until the test releases it. Ignores cancellation, like a slow network.
final class GatedChecker: CountryChecking {
    private let pending = Mutex<(calls: Int, waiting: [Int: CheckedContinuation<String?, Never>])>((0, [:]))
    var calls: Int {
        pending.withLock { $0.calls }
    }

    func check() async -> CountryResult {
        let country = await withCheckedContinuation { (continuation: CheckedContinuation<String?, Never>) in
            pending
                .withLock { pendingState in
                    pendingState.waiting[pendingState.calls] = continuation; pendingState.calls += 1
                }
        }
        return CountryResult(country: country, address: nil, outcomes: [])
    }

    /// Releases call number `call` (0-based).
    func release(_ call: Int, with country: String?) {
        let continuation = pending.withLock { $0.waiting.removeValue(forKey: call) }
        continuation?.resume(returning: country)
    }
}

final class RecordingSink: SnapshotSink {
    private let sent = Mutex<[GuardSnapshot]>([])
    var snapshots: [GuardSnapshot] {
        sent.withLock { $0 }
    }

    func send(_ snapshot: GuardSnapshot) async {
        sent.withLock { $0.append(snapshot) }
    }
}

final class TestNow: Sendable {
    private let value = Mutex(Date(timeIntervalSince1970: 1000))
    var date: Date {
        value.withLock { $0 }
    }

    func advance(_ seconds: TimeInterval) {
        value.withLock { $0 += seconds }
    }
}

// MARK: - Helpers

private func settings(_ edit: (inout GuardSettings) -> Void = { _ in }) -> GuardSettings {
    var configuration = GuardSettings()
    configuration.allowedCountries = ["DE"]
    edit(&configuration)
    return configuration
}

@MainActor
private func makeCoordinator(
    _ checker: any CountryChecking,
    settings configuration: GuardSettings = settings(),
    clock: TestClock = TestClock(),
    now: TestNow = TestNow()
)
    -> (GuardCoordinator, RecordingSink)
{
    let sink = RecordingSink()
    let coordinator = GuardCoordinator(
        settings: configuration,
        checker: checker,
        sink: sink,
        clock: clock,
        now: { now.date }
    )
    return (coordinator, sink)
}

/// Polls (real time) until `condition` holds; fails the test after ~2 s.
@MainActor
private func waitUntil(_ what: String = "condition", _ condition: @MainActor () -> Bool) async throws {
    for _ in 0 ..< 2000 {
        if condition() {
            return
        }
        try await Task.sleep(for: .milliseconds(1))
    }
    Issue.record("timed out waiting for \(what)")
}

// MARK: - Tests

@MainActor
struct GuardCoordinatorTests {
    @Test func historyCapsAt30() async {
        let (coordinator, _) = makeCoordinator(ScriptedChecker(["DE", "RU"]))
        coordinator.handle(.started)
        for _ in 0 ..< 35 {
            await coordinator.checkNow()
        }
        #expect(coordinator.history.count == 30)
        #expect(coordinator.history.allSatisfy { !$0.good }) // the oldest (good) mark was dropped
        #expect(coordinator.lastResult?.country == "RU")
        #expect(coordinator.lastCheckAt != nil)
    }

    @Test func sendsSnapshotOnStateChange() async {
        let (coordinator, sink) = makeCoordinator(ScriptedChecker(["RU"]))
        coordinator.handle(.started)
        await coordinator.checkNow()
        await coordinator.checkNow()
        await coordinator.settle()
        #expect(coordinator.state == .blocked(.countryNotAllowed))
        let sent = sink.snapshots
        #expect(sent.count >= 2)
        #expect(sent.last?.blocked == true)
        #expect(sent.last?.reason == .countryNotAllowed)
        let revisions = sent.map(\.revision)
        #expect(revisions == Array(1 ... sent.count))
    }

    @Test func startedBeforeFirstSnapshot() async {
        let (coordinator, sink) = makeCoordinator(GatedChecker())
        coordinator.handle(.settingsChanged(settings { $0.strictMode = true }))
        await coordinator.settle()
        #expect(sink.snapshots.isEmpty)
        coordinator.handle(.started)
        await coordinator.settle()
        #expect(sink.snapshots.first?.revision == 1)
        #expect(sink.snapshots.first?.blocked == true) // strict mode while checking
        #expect(coordinator.state == .checking)
    }

    @Test func settingsChangeSendsSnapshot() async {
        let (coordinator, sink) = makeCoordinator(ScriptedChecker(["DE"]))
        coordinator.handle(.started)
        await coordinator.checkNow()
        await coordinator.settle()
        let before = sink.snapshots.count
        coordinator.handle(.settingsChanged(settings { $0.rulesText = "example.com" }))
        await coordinator.settle()
        #expect(sink.snapshots.count == before + 1)
        #expect(sink.snapshots.last?.rules == ["example.com"])
    }

    @Test func listRulesReplaceGeositeLinesInTheSnapshot() async {
        let (coordinator, sink) = makeCoordinator(ScriptedChecker(["DE"]))
        coordinator.handle(.started)
        await coordinator.checkNow()
        coordinator.handle(.settingsChanged(settings {
            $0.rulesText = "full:a.com\ngeosite:tg\ngeosite:later\ngeosite:bad name\ndomain:b.com"
        }))
        await coordinator.settle()
        // A list that has not been downloaded adds nothing; a malformed line never reaches the filter.
        #expect(sink.snapshots.last?.rules == ["full:a.com", "domain:b.com"])

        let before = sink.snapshots.count
        coordinator.setListRules([
            "geosite:tg": ["domain:t.me", "domain:telegram.org"],
            "geosite:unused": ["domain:x.com"],
        ])
        await coordinator.settle()
        #expect(sink.snapshots.count == before + 1)
        #expect(sink.snapshots.last?.rules == ["full:a.com", "domain:t.me", "domain:telegram.org", "domain:b.com"])

        // The same data again, or data nobody refers to, sends nothing.
        coordinator.setListRules(["geosite:tg": ["domain:t.me", "domain:telegram.org"], "geosite:other": []])
        await coordinator.settle()
        #expect(sink.snapshots.count == before + 1)
    }

    @Test func singleFlightCheck() async throws {
        let checker = GatedChecker()
        let (coordinator, _) = makeCoordinator(checker)
        coordinator.handle(.started)
        try await waitUntil("first check") { checker.calls == 1 }
        coordinator.handle(.networkChanged)
        coordinator.handle(.networkChanged)
        coordinator.handle(.networkChanged)
        try await waitUntil("second check") { checker.calls == 2 }
        // Plain checkNow calls join the in-flight check.
        let joiners = Task { @MainActor in await coordinator.checkNow() }
        let joiners2 = Task { @MainActor in await coordinator.checkNow() }
        for _ in 0 ..< 20 {
            await Task.yield()
        }
        checker.release(0, with: "DE")
        checker.release(1, with: "DE")
        #expect(await joiners.value)
        #expect(await joiners2.value)
        #expect(checker.calls <= 2)
        #expect(coordinator.state != .checking)
        #expect(coordinator.state == .allowed)
    }

    @Test func staleResultAfterNetworkChangeDiscarded() async throws {
        let checker = GatedChecker()
        let (coordinator, _) = makeCoordinator(checker)
        coordinator.handle(.started)
        try await waitUntil("first check") { checker.calls == 1 }
        coordinator.handle(.networkChanged)
        try await waitUntil("second check") { checker.calls == 2 }
        checker.release(0, with: "DE")
        try await waitUntil("stale result discarded") { coordinator.discardedResults == 1 }
        #expect(coordinator.state == .checking)
        #expect(coordinator.lastResult == nil)
        #expect(coordinator.history.isEmpty)
        checker.release(1, with: "DE")
        try await waitUntil("fresh result applied") { coordinator.state == .allowed }
        #expect(coordinator.history.count == 1)
    }

    @Test func exemptHostsFromSources() async {
        let configuration = settings {
            $0.sources = [
                IPSource(url: URL(string: "https://Geo.Example.TEST/x")!, parser: .plainText),
                IPSource(url: URL(string: "https://off.test/")!, parser: .plainText, enabled: false),
                IPSource(url: URL(string: "https://c.test/trace")!, parser: .cloudflareTrace),
                IPSource(url: URL(string: "https://c.test/other")!, parser: .plainText),
            ]
        }
        let (coordinator, sink) = makeCoordinator(GatedChecker(), settings: configuration)
        coordinator.handle(.started)
        await coordinator.settle()
        #expect(sink.snapshots.last?.exemptHosts == ["geo.example.test", "c.test"])
    }

    @Test func blockedSinceSetAndCleared() async {
        let now = TestNow()
        let (coordinator, _) = makeCoordinator(ScriptedChecker(["RU", "RU", "DE", "DE"]), now: now)
        coordinator.handle(.started)
        #expect(coordinator.blockedSince == nil)
        await coordinator.checkNow()
        // The first bad result pauses at once.
        #expect(coordinator.blockedSince == now.date)
        let since = now.date
        now.advance(2)
        await coordinator.checkNow()
        #expect(coordinator.blockedSince == since) // stays at the moment blocking began
        now.advance(5)
        await coordinator.checkNow()
        #expect(coordinator.state == .blocked(.countryNotAllowed)) // one good result only starts confirmation
        now.advance(5)
        await coordinator.checkNow()
        #expect(coordinator.state == .allowed)
        #expect(coordinator.blockedSince == nil)
    }

    @Test func scheduledCheckRunsOnClock() async throws {
        let clock = TestClock()
        let checker = ScriptedChecker(["DE"])
        let (coordinator, _) = makeCoordinator(checker, clock: clock)
        coordinator.handle(.started)
        await coordinator.checkNow()
        #expect(checker.calls == 1)
        try await waitUntil("timer armed") { clock.sleeperCount == 1 }
        clock.advance(by: .seconds(29))
        #expect(checker.calls == 1)
        clock.advance(by: .seconds(1))
        try await waitUntil("timer check") { checker.calls == 2 }
        try await waitUntil("timer re-armed") { clock.sleeperCount == 1 }
    }

    @Test func rescheduleCancelsPreviousTimer() async throws {
        let clock = TestClock()
        let checker = ScriptedChecker(["DE"])
        let (coordinator, _) = makeCoordinator(checker, clock: clock)
        coordinator.handle(.started)
        await coordinator.checkNow()
        try await waitUntil("timer armed") { clock.sleeperCount == 1 }
        await coordinator.checkNow() // new result → new schedule; the old timer must be cancelled
        try await waitUntil("old timer cancelled") { clock.sleeperCount == 1 && checker.calls == 2 }
        clock.advance(by: .seconds(30))
        try await waitUntil("one timer check") { checker.calls == 3 }
        for _ in 0 ..< 20 {
            await Task.yield()
        }
        #expect(checker.calls == 3)
    }

    @Test func offProtectionDoesNotCheck() async {
        let checker = ScriptedChecker(["DE"])
        let (coordinator, sink) = makeCoordinator(checker, settings: settings { $0.protectionEnabled = false })
        coordinator.handle(.started)
        #expect(await coordinator.checkNow() == false)
        await coordinator.settle()
        #expect(checker.calls == 0)
        #expect(coordinator.state == .off)
        #expect(sink.snapshots.last?.enabled == false)
    }

    @Test func goodCheckRefreshesLastGoodInSnapshot() async {
        let now = TestNow()
        let (coordinator, sink) = makeCoordinator(ScriptedChecker(["DE"]), now: now)
        coordinator.handle(.started)
        await coordinator.checkNow()
        now.advance(30)
        await coordinator.checkNow()
        await coordinator.settle()
        #expect(sink.snapshots.last?.lastGoodCheckAt == now.date)
    }

    @Test func settingsChangeDuringCheckKeepsChecking() async throws {
        let checker = GatedChecker()
        let (coordinator, _) = makeCoordinator(checker)
        coordinator.handle(.started)
        try await waitUntil("first check") { checker.calls == 1 }
        coordinator.handle(.settingsChanged(settings {
            $0.sources = [IPSource(url: URL(string: "https://other.test/")!, parser: .plainText)]
        }))
        #expect(coordinator.progressInvariantHolds)
        checker.release(0, with: "DE")
        try await waitUntil("stale result discarded") { coordinator.discardedResults == 1 }
        #expect(coordinator.progressInvariantHolds)
        try await waitUntil("follow-up check") { checker.calls == 2 }
        checker.release(1, with: "DE")
        try await waitUntil("allowed") { coordinator.state == .allowed }
        #expect(coordinator.progressInvariantHolds)
    }

    @Test(arguments: [GuardEvent.proxyDown, .tunnelLost, .didWake])
    func invalidatingEventKeepsChecking(_ event: GuardEvent) async throws {
        let checker = GatedChecker()
        let (coordinator, _) = makeCoordinator(checker)
        coordinator.handle(.started)
        try await waitUntil("first check") { checker.calls == 1 }
        coordinator.handle(event)
        #expect(coordinator.progressInvariantHolds)
        checker.release(0, with: "DE")
        try await waitUntil("stale result discarded") { coordinator.discardedResults == 1 }
        try await waitUntil("follow-up check") { checker.calls == 2 }
        checker.release(1, with: "RU")
        try await waitUntil("result applied") { coordinator.history.count == 1 }
        #expect(coordinator.progressInvariantHolds)
        if case .blocked = coordinator.state {} else {
            Issue.record("expected blocked, got \(coordinator.state)")
        }
    }
}

private struct SplitChecker: CountryChecking {
    func check() async -> CountryResult {
        let url = URL(string: "https://s.test/")!
        let outcomes = [
            SourceOutcome(url: url, country: "DE", address: nil, latency: nil, failure: nil, family: .ipv4),
            SourceOutcome(url: url, country: "RU", address: nil, latency: nil, failure: nil, family: .ipv6),
        ]
        return CountryResult(country: nil, address: nil, outcomes: outcomes)
    }
}

@MainActor
struct GuardCoordinatorConsensusTests {
    /// Sources that disagree give an unknown country: "pause when unknown" decides.
    @Test func disagreementIsUnknown() async {
        var configuration = settings()
        configuration.blockWhenUnknown = true
        let (coordinator, sink) = makeCoordinator(SplitChecker(), settings: configuration)
        coordinator.handle(.started)
        await coordinator.checkNow()
        await coordinator.settle()
        #expect(coordinator.state == .blocked(.countryUnknown))
        #expect(sink.snapshots.last?.blocked == true)
    }

    /// With unknown results ignored, a disagreement right after start still leaves traffic paused until
    /// a first good check.
    @Test func disagreementIsIgnoredWhenUnknownIsIgnored() async {
        var configuration = settings()
        configuration.blockWhenUnknown = false
        let (coordinator, sink) = makeCoordinator(SplitChecker(), settings: configuration)
        coordinator.handle(.started)
        await coordinator.checkNow()
        await coordinator.settle()
        #expect(coordinator.state == .checking)
        #expect(sink.snapshots.last?.blocked == true)
    }

    @Test func resolversAreSentWithSnapshots() async {
        let (coordinator, sink) = makeCoordinator(ScriptedChecker(["DE"]))
        coordinator.handle(.started)
        coordinator.setDNSResolvers(["192.0.2.53"])
        await coordinator.settle()
        #expect(sink.snapshots.last?.dnsResolvers == ["192.0.2.53"])
    }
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
        let (coordinator, sink) = makeCoordinator(ScriptedChecker(["DE"]), settings: listSettings())
        coordinator.handle(.started)
        coordinator.setListRules(["geosite:example": []], problems: true)
        await coordinator.settle()
        #expect(sink.snapshots.last?.rulesHaveProblems == true)
        coordinator.setListRules(["geosite:example": ["domain:a.test"]], problems: false)
        await coordinator.settle()
        #expect(sink.snapshots.last?.rulesHaveProblems == false)
        #expect(sink.snapshots.last?.rules == ["domain:a.test"])
    }

    @Test func unusableUpstreamRegexSetsTheFlag() async {
        let (coordinator, sink) = makeCoordinator(ScriptedChecker(["DE"]), settings: listSettings())
        coordinator.handle(.started)
        // Go syntax that the system regex engine rejects, and a pattern with a repeated group.
        coordinator.setListRules(["geosite:example": ["domain:a.test", "regexp:(?P<x>a)", "regexp:(a+)+b"]])
        await coordinator.settle()
        #expect(sink.snapshots.last?.rulesHaveProblems == true)
    }
}

private struct AllowedButDifferentChecker: CountryChecking {
    func check() async -> CountryResult {
        let url = URL(string: "https://s.test/")!
        let outcomes = [
            SourceOutcome(url: url, country: "DE", address: nil, latency: nil, failure: nil, family: .ipv4),
            SourceOutcome(url: url, country: "NL", address: nil, latency: nil, failure: nil, family: nil),
        ]
        return CountryResult(country: nil, address: nil, outcomes: outcomes)
    }
}

@MainActor
struct GuardCoordinatorBindingTests {
    /// The proxy and the direct path see two allowed countries: that is not a confirmation.
    @Test func disagreementBetweenAllowedCountriesIsUnknown() async {
        var configuration = GuardSettings()
        configuration.allowedCountries = ["DE", "NL"]
        configuration.blockWhenUnknown = true
        let (coordinator, _) = makeCoordinator(AllowedButDifferentChecker(), settings: configuration)
        coordinator.handle(.started)
        await coordinator.checkNow()
        #expect(coordinator.state == .blocked(.countryUnknown))
        #expect(coordinator.lastResult?.reportedCountries == ["DE", "NL"])
    }

    /// A good result counts from when its check started, so a check begun before a network change never
    /// looks newer than the change.
    @Test func goodCheckIsDatedAtItsStart() async throws {
        let now = TestNow()
        let checker = GatedChecker()
        let (coordinator, sink) = makeCoordinator(checker, now: now)
        coordinator.handle(.started)
        try await waitUntil("check started") { checker.calls == 1 }
        let startedAt = now.date
        now.advance(4)
        checker.release(0, with: "DE")
        try await waitUntil("result applied") { coordinator.history.count == 1 }
        await coordinator.settle()
        #expect(sink.snapshots.last?.lastGoodCheckAt == startedAt)
    }
}
