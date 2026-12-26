import Foundation
@testable import NetGuardCore
import os
import Testing

/// A temporary pause carries its end time to the filter, which ends it without the app.
struct PauseDeadlineTests {
    private typealias Engine = FilterEngine<Int>
    private let start = Date(timeIntervalSince1970: 1_000_000)
    private let listed = FlowInfo(host: "listed.test", remoteIP: "203.0.113.5", remotePort: 443)

    private func snapshot(revision: Int = 1, mode: BlockMode = .blockListed, pausedUntil: Date?) -> GuardSnapshot {
        GuardSnapshot(
            revision: revision, enabled: true, blocked: true, reason: .countryUnknown, mode: mode,
            rules: ["domain:listed.test"], exemptHosts: [], lastGoodCheckAt: nil, freshnessSeconds: 60,
            appAbsentPolicy: .keepLast, pausedUntil: pausedUntil
        )
    }

    /// Monotonic time the test moves on its own, apart from the wall clock.
    private final class Uptime: Sendable {
        private let seconds = OSAllocatedUnfairLock(initialState: TimeInterval(500))

        func advance(_ amount: TimeInterval) {
            seconds.withLock { $0 += amount }
        }

        func clock(boot: String = "boot") -> PauseClock {
            PauseClock(boot: boot) { [seconds] in seconds.withLock { $0 } }
        }
    }

    private func engine(
        stored: Data? = nil, pause: PauseRecord? = nil, at now: Date, clock: PauseClock = .system
    ) -> Engine {
        let core = FilterCore(stored: stored, configured: stored != nil, pause: pause, now: now, clock: clock)
        return Engine(core: core) { _ in .other }
    }

    private func apply(_ snapshot: GuardSnapshot, to engine: Engine, at now: Date) throws -> FilterCore.Persist? {
        let data = try JSONEncoder().encode(snapshot)
        return engine.apply(FilterCore.prepare(data), data: data, connection: 1, now: now).persist
    }

    private func open(_ engine: Engine, _ handle: Int, at now: Date) -> FlowDecision {
        engine.newFlow(handle, id: UUID(), info: listed, token: nil, now: now).action
    }

    @Test(arguments: [BlockMode.blockListed, .allowOnlyListed])
    func pauseEndsWithoutTheApp(mode: BlockMode) throws {
        let engine = engine(at: start)
        let end = start.addingTimeInterval(60)
        let persist = try apply(snapshot(mode: mode, pausedUntil: end), to: engine, at: start)
        guard case let .store(_, configured) = persist else {
            Issue.record("the paused snapshot is stored")
            return
        }
        #expect(configured)
        // The app is gone: nothing but the timer runs from here on.
        _ = engine.appLeaving(connection: 1, now: start)
        // Affected by the rules: the listed host, or in allow-only mode any other one.
        let host = mode == .blockListed ? listed : FlowInfo(
            host: "other.test",
            remoteIP: "203.0.113.6",
            remotePort: 443
        )
        let during = start.addingTimeInterval(30)
        #expect(engine.newFlow(1, id: UUID(), info: host, token: nil, now: during).action == .inspect)
        #expect(engine.tick(now: start.addingTimeInterval(59)).drops.isEmpty)
        let effects = engine.tick(now: end)
        #expect(effects.drops == [1])
        #expect(engine.newFlow(2, id: UUID(), info: host, token: nil, now: end).action == .drop)
    }

    /// A one-minute pause in force, with what the extension stores for it.
    private struct Running {
        let engine: Engine
        let data: Data
        let record: PauseRecord
    }

    private func paused(_ uptime: Uptime) throws -> Running {
        let end = start.addingTimeInterval(60)
        let data = try JSONEncoder().encode(snapshot(pausedUntil: end))
        let engine = engine(at: start, clock: uptime.clock())
        _ = engine.apply(FilterCore.prepare(data), data: data, connection: 1, now: start)
        let record = try #require(engine.pauseRecord)
        return Running(engine: engine, data: data, record: record)
    }

    @Test func clockSetBackDoesNotLengthenThePause() throws {
        let uptime = Uptime()
        let engine = try paused(uptime).engine
        #expect(open(engine, 1, at: start) == .inspect)
        uptime.advance(60)
        // An hour back on the wall clock, a minute on the monotonic one.
        let now = start.addingTimeInterval(-3600)
        #expect(engine.tick(now: now).drops == [1])
        #expect(engine.pauseRecord?.ended == true)
        #expect(open(engine, 2, at: now) == .drop)
    }

    @Test func anEndedPauseStaysEndedWhenTheAppSendsItAgain() throws {
        let uptime = Uptime()
        let running = try paused(uptime)
        let engine = running.engine, record = running.record
        _ = engine.tick(now: record.until)
        let again = try JSONEncoder().encode(snapshot(revision: 2, pausedUntil: record.until))
        let past = start.addingTimeInterval(-3600)
        _ = engine.apply(FilterCore.prepare(again), data: again, connection: 1, now: past)
        #expect(open(engine, 1, at: past) == .drop)
    }

    @Test func restartDuringThePauseKeepsItsDeadline() throws {
        let uptime = Uptime()
        let running = try paused(uptime)
        let data = running.data, record = running.record
        uptime.advance(30)
        let past = start.addingTimeInterval(-3600)
        let restarted = engine(stored: data, pause: record, at: past, clock: uptime.clock())
        #expect(open(restarted, 1, at: past) == .inspect)
        uptime.advance(30)
        #expect(restarted.tick(now: past).drops == [1])
    }

    @Test func restartAfterThePauseNeverStartsItAgain() throws {
        let uptime = Uptime()
        let running = try paused(uptime)
        let engine = running.engine, data = running.data
        _ = engine.tick(now: start.addingTimeInterval(60))
        let ended = try #require(engine.pauseRecord)
        let stored = try JSONDecoder().decode(PauseRecord.self, from: JSONEncoder().encode(ended))
        let past = start.addingTimeInterval(-3600)
        let restarted = self.engine(stored: data, pause: stored, at: past, clock: uptime.clock())
        #expect(open(restarted, 1, at: past) == .drop)
    }

    @Test func aStoredSnapshotPausesOnlyWithItsRecordFromThisBoot() throws {
        let uptime = Uptime()
        let running = try paused(uptime)
        let data = running.data, record = running.record
        let unrecorded = engine(stored: data, at: start, clock: uptime.clock())
        #expect(open(unrecorded, 1, at: start) == .drop)
        let rebooted = engine(stored: data, pause: record, at: start, clock: uptime.clock(boot: "next"))
        #expect(open(rebooted, 1, at: start) == .drop)
    }

    @Test func pingReportsNoLivePauseAfterMonotonicExpiryDespiteClockRollback() throws {
        let uptime = Uptime()
        let running = try paused(uptime)
        let rolledBack = start.addingTimeInterval(-90)
        func reply(_ record: PauseRecord?) -> String {
            FilterVersion.pingReply(
                revision: 1, version: "1.0 (37)",
                activePauseEnd: record?.activeEnd(now: rolledBack, clock: uptime.clock()),
                pauseRemaining: record?.remaining(now: rolledBack, clock: uptime.clock())
            )
        }
        #expect(FilterVersion.activePauseEnd(inPing: reply(running.record)) == running.record.until)
        uptime.advance(30)
        #expect(FilterVersion.pauseRemaining(inPing: reply(running.record)) == 30)
        uptime.advance(30)
        // Even before tick marks the record ended, its monotonic deadline rules it out.
        #expect(FilterVersion.activePauseEnd(inPing: reply(running.engine.pauseRecord)) == nil)
        #expect(FilterVersion.pauseRemaining(inPing: reply(running.engine.pauseRecord)) == nil)
        _ = running.engine.tick(now: rolledBack)
        #expect(running.engine.pauseRecord?.ended == true)
        #expect(FilterVersion.activePauseEnd(inPing: reply(running.engine.pauseRecord)) == nil)
        #expect(FilterVersion.activePauseEnd(inPing: reply(nil)) == nil)
    }

    @Test(arguments: ["", "none", "nan", "inf", "-1", "0"])
    func missingOrInvalidRemainingTimeCannotAuthorizeRestoration(value: String) {
        let left = value.isEmpty ? "" : " pause-left=\(value)"
        let reply = "NetGuardFilter revision 1 pause-state=1000060\(left) pause-deadline version 1.0 (37)"
        #expect(FilterVersion.activePauseEnd(inPing: reply) != nil) // Compatible pause-state remains readable.
        #expect(FilterVersion.pauseRemaining(inPing: reply) == nil)
    }

    @Test func onlyACurrentExtensionConfirmsDeadlines() {
        let reply = FilterVersion.pingReply(revision: 3, version: "1.0 (37)")
        #expect(FilterVersion.supportsPauseDeadline(pingReply: reply))
        #expect(FilterVersion.version(inPing: reply) == "1.0 (37)")
        for old in ["NetGuardFilter revision 3 version 1.0 (36)", "NetGuardFilter revision 3", "other"] {
            #expect(!FilterVersion.supportsPauseDeadline(pingReply: old))
        }
    }

    @Test func expiredOrMissingDeadlineIsNotPaused() throws {
        for pausedUntil in [nil, start, start.addingTimeInterval(-1)] as [Date?] {
            let engine = engine(at: start)
            _ = try apply(snapshot(pausedUntil: pausedUntil), to: engine, at: start)
            #expect(open(engine, 1, at: start) == .drop)
        }
    }

    @Test func aNewSnapshotEndsThePauseForOpenFlows() throws {
        let engine = engine(at: start)
        _ = try apply(snapshot(pausedUntil: start.addingTimeInterval(60)), to: engine, at: start)
        #expect(open(engine, 1, at: start) == .inspect)
        let data = try JSONEncoder().encode(snapshot(revision: 2, pausedUntil: nil))
        let effects = engine.apply(FilterCore.prepare(data), data: data, connection: 1, now: start).effects
        #expect(effects.drops == [1])
    }

    @Test func machineSendsABlockingSnapshotWithTheDeadline() {
        var settings = GuardSettings()
        settings.allowedCountries = ["DE"]
        var machine = GuardStateMachine(settings: settings)
        _ = machine.handle(.started, now: start)
        settings.pausedUntil = start.addingTimeInterval(60)
        _ = machine.handle(.settingsChanged(settings), now: start)
        #expect(machine.state == .off && !machine.trafficBlocked)
        let paused = machine.snapshot(revision: 1, exemptHosts: [])
        #expect(paused.enabled && paused.blocked && paused.pausedUntil == settings.pausedUntil)

        settings.pausedUntil = nil
        _ = machine.handle(.settingsChanged(settings), now: start)
        let resumed = machine.snapshot(revision: 2, exemptHosts: [])
        #expect(resumed.enabled && resumed.blocked && resumed.pausedUntil == nil)
    }

    @Test func protectionThatIsOffSendsNoDeadline() {
        var off = GuardSettings()
        off.allowedCountries = ["DE"]
        off.protectionEnabled = false
        off.pausedUntil = start.addingTimeInterval(60)
        let snapshot = GuardStateMachine(settings: off).snapshot(revision: 1, exemptHosts: [])
        #expect(!snapshot.enabled && snapshot.pausedUntil == nil)
    }

    @Test func deadlineRoundTripsAndOldSnapshotsHaveNone() throws {
        let paused = snapshot(pausedUntil: start)
        #expect(try JSONDecoder().decode(GuardSnapshot.self, from: JSONEncoder().encode(paused)) == paused)
        let encoded = try JSONEncoder().encode(snapshot(pausedUntil: nil))
        #expect(!String(decoding: encoded, as: UTF8.self).contains("pausedUntil"))
        #expect(try JSONDecoder().decode(GuardSnapshot.self, from: encoded).pausedUntil == nil)
    }
}
