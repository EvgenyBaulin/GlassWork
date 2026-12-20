import Foundation
@testable import GlassWorkCore
import Testing

private actor UpdateSleepProbe {
    struct Call: Equatable { let delay: TimeInterval; let tolerance: TimeInterval }
    var calls: [Call] = []
    var cancellations = 0
    private var waiting: CheckedContinuation<Void, Never>?

    func sleep(_ delay: TimeInterval, tolerance: TimeInterval) async throws {
        calls.append(Call(delay: delay, tolerance: tolerance))
        waiting?.resume()
        waiting = nil
        do { try await Task.sleep(for: .seconds(3600)) } catch {
            cancellations += 1
            throw error
        }
    }

    func waitForSleep() async {
        if !calls.isEmpty { return }
        await withCheckedContinuation { waiting = $0 }
    }
}

@MainActor
struct UpdatesSchedulingTests {
    @Test func disabledModuleOrAutomaticChecksOwnNoTimer() async {
        let launch = Date(timeIntervalSince1970: 1000)
        let schedule = UpdatesSchedule(launchedAt: launch)
        let probe = UpdateSleepProbe()
        let timer = UpdatesTimer(now: { launch }, sleep: { try await probe.sleep($0, tolerance: $1) }) {
            Issue.record("Disabled automatic checks must not fire")
        }
        for (automatic, enabled) in [(true, false), (false, true), (false, false)] {
            timer.schedule(at: schedule.nextRunDate(lastCheck: nil, automatic: automatic, moduleEnabled: enabled))
            #expect(timer.nextRunDate == nil)
        }
        #expect(await probe.calls.isEmpty)
        timer.schedule(at: schedule.nextRunDate(lastCheck: nil, automatic: true, moduleEnabled: true))
        await probe.waitForSleep()
        timer.schedule(at: schedule.nextRunDate(lastCheck: nil, automatic: false, moduleEnabled: true))
        #expect(timer.nextRunDate == nil)
        timer.schedule(at: schedule.nextRunDate(lastCheck: nil, automatic: true, moduleEnabled: false))
        #expect(timer.nextRunDate == nil)
        #expect(await probe.calls == [.init(delay: 120, tolerance: 12)])
    }

    @Test func schedulesDeadlineDirectlyAndDoesNotRestartUnchangedDeadline() async {
        let launch = Date(timeIntervalSince1970: 1000)
        let schedule = UpdatesSchedule(launchedAt: launch)
        let last = launch.addingTimeInterval(600)
        let due = schedule.nextRunDate(lastCheck: last, automatic: true, moduleEnabled: true)
        #expect(due == last.addingTimeInterval(21600))
        let probe = UpdateSleepProbe()
        let timer = UpdatesTimer(now: { launch }, sleep: { try await probe.sleep($0, tolerance: $1) }, action: {})
        timer.schedule(at: due)
        await probe.waitForSleep()
        timer.schedule(at: due)
        #expect(await probe.calls == [.init(delay: 22200, tolerance: 2220)])
        timer.schedule(at: nil)
    }

    @Test func pausesRemoveDeadlineAndWakeUsesOriginalDueDate() {
        let launch = Date(timeIntervalSince1970: 1000)
        var schedule = UpdatesSchedule(launchedAt: launch)
        let first = launch.addingTimeInterval(120)
        #expect(schedule.nextRunDate(lastCheck: nil, automatic: true, moduleEnabled: true) == first)
        schedule.pauseReasons = ["sleep", "lock"]
        #expect(schedule.nextRunDate(lastCheck: nil, automatic: true, moduleEnabled: true) == nil)
        schedule.pauseReasons.remove("sleep")
        #expect(schedule.nextRunDate(lastCheck: nil, automatic: true, moduleEnabled: true) == nil)
        schedule.pauseReasons.remove("lock")
        #expect(schedule.isDue(at: first.addingTimeInterval(300), lastCheck: nil, automatic: true))
    }

    @Test func firedTimerClearsItselfAndCanBeRearmed() async {
        let now = Date(timeIntervalSince1970: 1000)
        var fired = 0
        let timer = UpdatesTimer(now: { now }, sleep: { delay, tolerance in
            #expect(delay == 0)
            #expect(tolerance == 0)
        }) { fired += 1 }
        for expected in 1 ... 2 {
            timer.schedule(at: now.addingTimeInterval(-60))
            // The sleeping task inherits this actor, so yielding lets the immediate deadline fire.
            while fired < expected { await Task.yield() }
            #expect(timer.nextRunDate == nil)
        }
    }

    @Test func manualCheckWorksWithBothAutomaticGatesDisabled() async {
        var settings = UpdatesSettings()
        settings.autoCheck = false
        let schedule = UpdatesSchedule()
        let timer = UpdatesTimer(action: { Issue.record("Unexpected automatic check") })
        timer.schedule(at: schedule.nextRunDate(lastCheck: nil, automatic: settings.autoCheck, moduleEnabled: false))
        let store = UpdatesStore(sources: [UpdateTestSource(id: .npm) { [UpdateFixture.row()] }])
        store.apply(settings)
        await store.check()
        #expect(store.updates.count == 1)
        #expect(timer.nextRunDate == nil)
    }
}
