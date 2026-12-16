import Foundation
@testable import NetGuardCore
import Testing

struct FilterCoreTests {
    let now = Date(timeIntervalSince1970: 1_000_000)

    func data(_ snapshot: GuardSnapshot) throws -> Data {
        try JSONEncoder().encode(snapshot)
    }

    func open(revision: Int = 1, policy: AppAbsentPolicy = .block) -> GuardSnapshot {
        GuardSnapshot(
            revision: revision, enabled: true, blocked: false, reason: nil, mode: .allowOnlyListed,
            rules: ["full:a.com"], exemptHosts: [], lastGoodCheckAt: now, freshnessSeconds: nil,
            appAbsentPolicy: policy
        )
    }

    let web = FlowInfo(host: "example.com", remoteIP: "93.184.216.34", remotePort: 443)

    // MARK: Boot (A1)

    @Test func neverConfiguredBootsOpen() {
        let core = FilterCore(stored: nil, configured: nil)
        #expect(core.boot == .unconfigured)
        #expect(!core.snapshot.blocked)
    }

    @Test func configuredButUnreadableBootsClosed() {
        let core = FilterCore(stored: Data("garbage".utf8), configured: true)
        #expect(core.boot == .closed)
        #expect(core.decider.decide(web, now: now, appLastSeen: now) == .drop)
    }

    @Test func storedDataWithoutMarkerCountsAsConfigured() {
        // Written by a version that had no marker yet.
        let core = FilterCore(stored: Data("{}".utf8), configured: nil)
        #expect(core.boot == .closed)
    }

    @Test func configuredButMissingBootsClosed() {
        #expect(FilterCore(stored: nil, configured: true).boot == .closed)
        #expect(FilterCore(stored: nil, configured: false).boot == .unconfigured)
    }

    @Test func storedSnapshotIsUsed() throws {
        let core = try FilterCore(stored: data(open()), configured: true)
        #expect(core.boot == .stored)
        #expect(core.snapshot.rules == ["full:a.com"])
    }

    @Test func closedUntilFirstSnapshotApplied() throws {
        var core = FilterCore(stored: nil, configured: true)
        #expect(core.decider.decide(web, now: now, appLastSeen: now) == .drop)
        let (result, persist) = try core.apply(data(open()), connection: 1, now: now)
        #expect(result == .adopted)
        guard case let .store(_, configured) = persist else { Issue.record("not stored"); return }
        #expect(configured)
        #expect(core.decider.decide(web, now: now, appLastSeen: core.appLastSeen) != .drop)
    }

    @Test func disabledSnapshotClearsMarker() throws {
        var core = FilterCore(stored: nil, configured: nil)
        var off = open()
        off.enabled = false
        let (_, persist) = try core.apply(data(off), connection: 1, now: now)
        guard case let .store(_, configured) = persist else { Issue.record("not stored"); return }
        #expect(!configured)
    }

    // MARK: Liveness and undecodable snapshots (A2)

    @Test func undecodableSnapshotFromCurrentConnectionCloses() throws {
        var core = FilterCore(stored: nil, configured: nil)
        _ = try core.apply(data(open()), connection: 1, now: now)
        let (result, persist) = core.apply(Data("{\"new\":1}".utf8), connection: 2, now: now)
        #expect(result == .undecodable)
        #expect(persist == .clearSnapshot)
        #expect(core.decider.decide(web, now: now, appLastSeen: now) == .drop)
        // The older connection cannot reopen it.
        let result1 = try core.apply(data(open(revision: 9)), connection: 1, now: now)
        #expect(result1.0 == .rejectedOldConnection)
        #expect(core.snapshot.blocked)
    }

    @Test func undecodableFromOlderConnectionIsIgnored() throws {
        var core = FilterCore(stored: nil, configured: nil)
        _ = try core.apply(data(open()), connection: 2, now: now)
        let result2 = core.apply(Data("x".utf8), connection: 1, now: now)
        #expect(result2.0 == .rejectedOldConnection)
        #expect(!core.snapshot.blocked)
    }

    @Test func heartbeatCountsOnlyForAcceptedConnection() throws {
        var core = FilterCore(stored: nil, configured: nil)
        _ = try core.apply(data(open()), connection: 1, now: now)
        let later = now.addingTimeInterval(20)
        // A connection whose snapshots are refused keeps pinging: it must not keep the old state alive.
        let result3 = core.heartbeat(connection: 2, now: later)
        #expect(!result3)
        #expect(core.effectivelyBlocked(now: later))
        let result4 = core.heartbeat(connection: 1, now: later)
        #expect(result4)
        #expect(!core.effectivelyBlocked(now: later))
    }

    @Test func heartbeatAfterUndecodableDoesNotCount() throws {
        var core = FilterCore(stored: nil, configured: nil)
        _ = try core.apply(data(open()), connection: 1, now: now)
        _ = core.apply(Data("x".utf8), connection: 2, now: now)
        let result5 = core.heartbeat(connection: 2, now: now)
        #expect(!result5)
        let result6 = core.heartbeat(connection: 1, now: now)
        #expect(!result6)
    }

    // MARK: App leaving (D2)

    @Test func appLeavingAppliesAbsentPolicyAtOnce() throws {
        var core = FilterCore(stored: nil, configured: nil)
        _ = try core.apply(data(open()), connection: 1, now: now)
        #expect(!core.effectivelyBlocked(now: now))
        let result7 = core.appLeaving(connection: 1)
        #expect(result7)
        #expect(core.effectivelyBlocked(now: now))
        let result8 = core.heartbeat(connection: 1, now: now)
        #expect(!result8)
    }

    @Test func appLeavingKeepLastPolicy() throws {
        var core = FilterCore(stored: nil, configured: nil)
        _ = try core.apply(data(open(policy: .keepLast)), connection: 1, now: now)
        core.appLeaving(connection: 1)
        #expect(!core.effectivelyBlocked(now: now))
    }

    @Test func absentAfterSixSeconds() throws {
        var core = FilterCore(stored: nil, configured: nil)
        _ = try core.apply(data(open()), connection: 1, now: now)
        #expect(!core.effectivelyBlocked(now: now.addingTimeInterval(5.9)))
        #expect(core.effectivelyBlocked(now: now.addingTimeInterval(6.1)))
    }

    // MARK: Network change (D1)

    @Test func pathChangeMakesAffectedFlowsStaleUntilNewerGoodCheck() throws {
        var core = FilterCore(stored: nil, configured: nil)
        _ = try core.apply(data(open()), connection: 1, now: now)
        let wifi = PathSignature(
            satisfied: true, interfaces: ["en0"], gateways: ["192.168.1.1"], ipv4: true, ipv6: true
        )
        var other = wifi
        other.gateways = ["10.0.0.1"]
        let result9 = core.pathUpdate(wifi, now: now)
        #expect(!result9)
        let result10 = core.pathUpdate(wifi, now: now.addingTimeInterval(1))
        #expect(!result10)
        let changeAt = now.addingTimeInterval(2)
        let result11 = core.pathUpdate(other, now: changeAt)
        #expect(result11)
        #expect(core.pathStale())
        let decider = core.decider
        let decided = decider.decide(web, now: changeAt, appLastSeen: changeAt, pathChangedAt: core.pathChangedAt)
        #expect(decided == .pauseForFreshCheck)
        #expect(decider.dataDecision(
            for: decider.classify(web), now: changeAt, appLastSeen: changeAt, pathChangedAt: core.pathChangedAt
        ) == .pause)
        var confirmed = open(revision: 2)
        confirmed.lastGoodCheckAt = changeAt.addingTimeInterval(1)
        _ = try core.apply(data(confirmed), connection: 1, now: changeAt)
        #expect(!core.pathStale())
    }
}

struct ConnectionArbiterTests {
    let now = Date(timeIntervalSince1970: 1_000_000)

    @Test func firstConnectionIsPromoted() {
        var arbiter = ConnectionArbiter()
        let result12 = arbiter.authorize(sequence: 1, now: now)
        #expect(result12 == .promote(replacing: false))
        let result13 = arbiter.authorize(sequence: 1, now: now)
        #expect(result13 == .current)
    }

    @Test func secondInstanceCannotTakeOverALiveLink() {
        var arbiter = ConnectionArbiter()
        _ = arbiter.authorize(sequence: 1, now: now)
        let result14 = arbiter.authorize(sequence: 2, now: now.addingTimeInterval(1))
        #expect(result14 == .refuse)
        #expect(arbiter.currentSequence == 1)
    }

    @Test func newConnectionPromotedAfterCurrentGoes() {
        var arbiter = ConnectionArbiter()
        _ = arbiter.authorize(sequence: 1, now: now)
        arbiter.gone(sequence: 1)
        let result15 = arbiter.authorize(sequence: 2, now: now)
        #expect(result15 == .promote(replacing: false))
    }

    @Test func silentCurrentCanBeReplaced() {
        var arbiter = ConnectionArbiter()
        _ = arbiter.authorize(sequence: 1, now: now)
        let result16 = arbiter.authorize(sequence: 2, now: now.addingTimeInterval(7))
        #expect(result16 == .promote(replacing: true))
    }

    @Test func olderConnectionNeverReturns() {
        var arbiter = ConnectionArbiter()
        _ = arbiter.authorize(sequence: 2, now: now)
        arbiter.gone(sequence: 2)
        let result17 = arbiter.authorize(sequence: 1, now: now)
        #expect(result17 == .refuse)
    }

    @Test func goneOfANonCurrentIsIgnored() {
        var arbiter = ConnectionArbiter()
        _ = arbiter.authorize(sequence: 2, now: now)
        arbiter.gone(sequence: 1)
        let result18 = arbiter.authorize(sequence: 3, now: now)
        #expect(result18 == .refuse)
    }
}

struct FilterCoreGenerationTests {
    @Test func generationChangesOnlyWhenClassesMayChange() throws {
        var core = FilterCore(stored: nil, configured: nil)
        let now = Date(timeIntervalSince1970: 5)
        var snapshot = GuardSnapshot.unconfigured
        snapshot.revision = 1
        _ = try core.apply(JSONEncoder().encode(snapshot), connection: 1, now: now)
        let base = core.generation
        snapshot.revision = 2
        snapshot.blocked = true
        snapshot.lastGoodCheckAt = now
        _ = try core.apply(JSONEncoder().encode(snapshot), connection: 1, now: now)
        #expect(core.generation == base)
        snapshot.revision = 3
        snapshot.rules = ["domain:a.test"]
        _ = try core.apply(JSONEncoder().encode(snapshot), connection: 1, now: now)
        #expect(core.generation != base)
    }
}

struct FlowDeciderReuseTests {
    @Test func routineSnapshotReusesCompiledRules() {
        var snapshot = GuardSnapshot.unconfigured
        snapshot.rules = ["domain:a.test"]
        let first = FlowDecider(snapshot: snapshot)
        var next = snapshot
        next.blocked = true
        let reused = FlowDecider(snapshot: next, reusing: first)
        #expect(reused.snapshot.blocked)
        #expect(reused.classify(FlowInfo(host: "x.a.test", remoteIP: "203.0.113.1", remotePort: 443)) == .affected)
        var changed = snapshot
        changed.rules = ["domain:b.test"]
        let recompiled = FlowDecider(snapshot: changed, reusing: first)
        let flow = FlowInfo(host: "x.a.test", remoteIP: "203.0.113.1", remotePort: 443)
        #expect(recompiled.classify(flow) == .unaffected)
    }
}

struct StrictPauseTests {
    @Test func enteringAPauseInAllowOnlyModeIsReportedOnce() throws {
        let now = Date(timeIntervalSince1970: 5)
        var core = FilterCore(stored: nil, configured: nil)
        var snapshot = GuardSnapshot.unconfigured
        snapshot.revision = 1
        snapshot.mode = .allowOnlyListed
        _ = try core.apply(JSONEncoder().encode(snapshot), connection: 1, now: now)
        let step1 = core.enterStrictPause(now: now)
        #expect(!step1)
        snapshot.revision = 2
        snapshot.blocked = true
        _ = try core.apply(JSONEncoder().encode(snapshot), connection: 1, now: now)
        let step2 = core.enterStrictPause(now: now)
        #expect(step2)
        let step3 = core.enterStrictPause(now: now)
        #expect(!step3)
        // Block-listed mode never drops listed-or-not open flows wholesale.
        snapshot.revision = 3
        snapshot.mode = .blockListed
        _ = try core.apply(JSONEncoder().encode(snapshot), connection: 1, now: now)
        let step4 = core.enterStrictPause(now: now)
        #expect(!step4)
    }
}
