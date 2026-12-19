import Foundation
@testable import GlassWorkCore
import Testing

struct SessionRestorePlanTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let boot = Date(timeIntervalSince1970: 1_799_000_000)

    private func plan(
        _ saved: SessionState,
        reboot: Bool = false,
        behavior: SessionRestoreBehavior = .withUndo
    ) -> SessionRestorePlan {
        SessionRestorePlan(saved: saved, bootTime: reboot ? now : boot, now: now, behavior: behavior)
    }

    @Test(arguments: [false, true])
    func keepAwakeDeadlines(reboot: Bool) {
        var saved = SessionState(bootTime: boot)
        saved.everyday.keepAwake = true
        #expect(plan(saved, reboot: reboot).state.everyday.keepAwake)
        let end = now.addingTimeInterval(31)
        saved.everyday.keepAwakeEnds = end
        #expect(plan(saved, reboot: reboot).state.everyday.keepAwakeEnds == end)
        saved.everyday.keepAwakeEnds = now
        #expect(!plan(saved, reboot: reboot).state.everyday.keepAwake)
        #expect(plan(saved, reboot: reboot).state.everyday.keepAwakeEnds == nil)
    }

    @Test(arguments: [FanMode.auto, .max, .custom, .curve])
    func fanModeRequiresSameBoot(mode: FanMode) {
        var saved = SessionState(bootTime: boot)
        saved.fans.mode = mode
        #expect(plan(saved).state.fans.mode == mode)
        #expect(plan(saved, reboot: true).state.fans.mode == .auto)
        #expect(SessionRestorePlan(saved: saved, bootTime: nil, now: now).state.fans.mode == .auto)
    }

    @Test(arguments: [false, true])
    func timersAndStopwatchIncludeTimeAway(reboot: Bool) {
        var saved = SessionState(bootTime: boot)
        let running = CountdownTimer(title: "Running", duration: 120, start: now.addingTimeInterval(-30))
        let done = CountdownTimer(title: "Done", duration: 20, start: now.addingTimeInterval(-30))
        var paused = CountdownTimer(title: "Paused", duration: 60, start: now.addingTimeInterval(-30))
        paused.togglePause(at: now.addingTimeInterval(-20))
        saved.everyday.timers = [running, done, paused]
        saved.everyday.stopwatch.toggle(at: now.addingTimeInterval(-300))
        let restored = plan(saved, reboot: reboot)
        #expect(restored.state.everyday.timers.map(\.id) == [running.id, paused.id])
        #expect(restored.state.everyday.timers[0].remaining(at: now) == 90)
        #expect(restored.state.everyday.timers[1].remaining(at: now) == 50)
        #expect(restored.state.everyday.stopwatch.elapsed(at: now) == 300)
        #expect(restored.finishedWhileAway == [done])
        #expect(restored.state.everyday.finishedTimers.first?.id == done.id)
        #expect(restored.state.everyday.finishedTimers.first?.finishedAt == done.endDate)
        #expect(plan(restored.state).finishedWhileAway.isEmpty)
    }

    @Test func alreadyFinishedTimersAreNotNotifiedAgain() throws {
        var saved = SessionState(bootTime: boot)
        let timer = CountdownTimer(title: "Done", duration: 5, start: now.addingTimeInterval(-20))
        saved.everyday.timers = [timer]
        saved.everyday.finishedTimers = try [FinishedTimer(timer, finishedAt: #require(timer.endDate))]
        #expect(plan(saved).finishedWhileAway.isEmpty)
        #expect(plan(saved).state.everyday.finishedTimers.count == 1)
    }

    @Test(arguments: [false, true])
    func pausedStopwatchStaysPaused(reboot: Bool) {
        var saved = SessionState(bootTime: boot)
        saved.everyday.stopwatch.accumulated = 42
        let result = plan(saved, reboot: reboot).state.everyday.stopwatch
        #expect(!result.isRunning)
        #expect(result.elapsed(at: now) == 42)
    }

    @Test(arguments: [false, true])
    func topUpUntilFull(reboot: Bool) {
        var saved = SessionState(bootTime: boot)
        saved.charging.isToppingUp = true
        #expect(plan(saved, reboot: reboot).state.charging.isToppingUp)
        #expect(!SessionRestorePlan(saved: saved, bootTime: boot, now: now, batteryPercent: 100)
            .state.charging.isToppingUp)
        #expect(SessionRestorePlan(saved: saved, bootTime: boot, now: now, batteryPercent: 99)
            .state.charging.isToppingUp)
    }

    @Test func protectionPauseRequiresFutureDeadlineAndSameBoot() {
        var saved = SessionState(bootTime: boot)
        #expect(plan(saved).state.netGuard.pauseEnds == nil)
        saved.netGuard.pauseEnds = now.addingTimeInterval(60)
        #expect(plan(saved).state.netGuard.pauseEnds == saved.netGuard.pauseEnds)
        #expect(plan(saved, reboot: true).state.netGuard.pauseEnds == nil)
        saved.netGuard.pauseEnds = now
        #expect(plan(saved).state.netGuard.pauseEnds == nil)
    }

    @Test func aSteppedClockIsNotAReboot() {
        var saved = SessionState(bootTime: boot)
        saved.fans.mode = .max
        let stepped = SessionRestorePlan(saved: saved, bootTime: boot.addingTimeInterval(8), now: now)
        #expect(stepped.state.fans.mode == .max)
        let rebooted = SessionRestorePlan(saved: saved, bootTime: boot.addingTimeInterval(600), now: now)
        #expect(rebooted.state.fans.mode == .auto)
    }

    @Test func finishedHistoryAloneIsNotARestoredState() throws {
        var saved = SessionState(bootTime: boot)
        let timer = CountdownTimer(title: "Old", duration: 5, start: now.addingTimeInterval(-600))
        saved.everyday.finishedTimers = try [FinishedTimer(timer, finishedAt: #require(timer.endDate))]
        #expect(!plan(saved).hasRestoredState)
        saved.everyday.timers = [CountdownTimer(title: "New", duration: 5, start: now.addingTimeInterval(-20))]
        #expect(plan(saved).hasRestoredState)
    }

    @Test func restorePreferencesAndUnknownSchema() {
        var saved = SessionState(bootTime: boot)
        saved.everyday.keepAwake = true
        saved.fans.mode = .max
        saved.charging.isToppingUp = true
        saved.netGuard.pauseEnds = now.addingTimeInterval(60)
        saved.everyday.timers = [CountdownTimer(title: "Done", duration: 1, start: boot)]
        #expect(plan(saved, behavior: .silently) == plan(saved))
        #expect(!plan(saved, behavior: .never).hasRestoredState)
        #expect(plan(saved, behavior: .never).finishedWhileAway.isEmpty)
        #expect(!plan(SessionState()).hasRestoredState)
        saved.version = 2
        #expect(!plan(saved).hasRestoredState)
    }
}

struct SessionPersistenceTests {
    @Test func roundTripAndAtomicReplacement() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = SessionStore(url: directory.appending(path: "session.json"))
        #expect(try store.load() == nil)
        var state = SessionState(bootTime: Date(timeIntervalSince1970: 100))
        state.everyday.keepAwake = true
        state.everyday.keepAwakeEnds = Date(timeIntervalSince1970: 200)
        state.everyday.timers = try [CountdownTimer(title: "Tea", duration: 60, start: #require(state.bootTime))]
        state.everyday.finishedTimers = try [FinishedTimer(
            state.everyday.timers[0],
            finishedAt: #require(state.bootTime)
        )]
        try state.everyday.stopwatch.toggle(at: #require(state.bootTime))
        state.fans.mode = .custom
        state.charging.isToppingUp = true
        state.netGuard.pauseEnds = Date(timeIntervalSince1970: 300)
        try store.save(state)
        #expect(try store.load() == state)
        state = SessionState()
        try store.save(state)
        #expect(try store.load() == state)
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path) == ["session.json"])
    }

    @Test func tolerantSectionsAndEntries() throws {
        let json = #"{"future":42,"fans":{"mode":"future"},"charging":{"isToppingUp":true},"#
            + #""everyday":{"keepAwake":true,"timers":[{},false],"stopwatch":"broken"}}"#
        let state = try JSONDecoder().decode(SessionState.self, from: Data(json.utf8))
        #expect(state.everyday.keepAwake)
        #expect(state.everyday.timers.isEmpty)
        #expect(state.everyday.stopwatch == Stopwatch())
        #expect(state.fans.mode == .auto)
        #expect(state.charging.isToppingUp)
        #expect(try JSONDecoder().decode(SessionState.self, from: Data("{}".utf8)) == SessionState())
    }

    @Test func settingsDefaultsAndUnknownKeysSurvive() throws {
        for json in ["{}", #"{"sessionRestore":"future"}"#, #"{"sessionRestore":42}"#] {
            #expect(try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8)).sessionRestore == .withUndo)
        }
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = SettingsFile(url: directory.appending(path: "settings.json"))
        try Data(#"{"future":42,"charging":{"future":true}}"#.utf8).write(to: file.url)
        var settings = try #require(try file.load())
        for behavior in SessionRestoreBehavior.allCases {
            settings.sessionRestore = behavior
            try file.save(settings)
            #expect(try file.load()?.sessionRestore == behavior)
        }
        let json = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file.url)) as? [String: Any])
        #expect(json["future"] as? Int == 42)
        #expect((json["charging"] as? [String: Any])?["future"] as? Bool == true)
    }
}
