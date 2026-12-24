import Foundation
@testable import NetGuardCore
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

    private func engine(stored: Data? = nil, at now: Date) -> Engine {
        Engine(core: FilterCore(stored: stored, configured: stored != nil, now: now)) { _ in .other }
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

    @Test func storedPauseSurvivesARestartOnlyUntilItsEnd() throws {
        let end = start.addingTimeInterval(60)
        let data = try JSONEncoder().encode(snapshot(pausedUntil: end))
        let during = engine(stored: data, at: start)
        #expect(open(during, 1, at: start) == .inspect)
        #expect(during.tick(now: end).drops == [1])
        let after = engine(stored: data, at: end)
        #expect(open(after, 1, at: end) == .drop)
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
