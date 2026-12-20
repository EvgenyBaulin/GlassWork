import Foundation
@testable import GlassWorkCore
import Testing

struct PollBackoffTests {
    @Test func staysQuickWhileSomethingIsFoundAndRelaxesWhenNothingIs() {
        var backoff = PollBackoff(active: 2, idle: 10, settleAfter: 3)
        #expect(backoff.interval == 2)
        backoff.record(foundSomething: false)
        backoff.record(foundSomething: false)
        #expect(backoff.interval == 2)
        backoff.record(foundSomething: false)
        #expect(backoff.interval == 10)
        backoff.record(foundSomething: false)
        #expect(backoff.interval == 10)
        backoff.record(foundSomething: true)
        #expect(backoff.interval == 2)
    }

    @Test func resetBringsTheShortIntervalBack() {
        var backoff = PollBackoff()
        for _ in 0 ..< 5 { backoff.record(foundSomething: false) }
        backoff.reset()
        #expect(backoff.interval == 2)
    }
}

struct TimerToleranceTests {
    @Test func toleranceIsAboutAFifthOfTheIntervalAtMost() {
        for interval in [1.0, 10, 30, 60, 600] {
            let tolerance = TimerTolerance.forInterval(interval)
            #expect(tolerance >= interval * 0.1)
            #expect(tolerance <= max(0.1, interval * 0.2))
        }
        #expect(TimerTolerance.forDeadline(in: 5) == 1)
        #expect(TimerTolerance.forDeadline(in: 100_000) == 60)
    }
}

struct SnapshotWriteGateTests {
    @Test func writesTheFirstThenSkipsWhenOnlyTheDateMoved() {
        var gate = SnapshotWriteGate(refreshAfter: 900)
        let start = Date(timeIntervalSince1970: 1000)
        var snapshot = WidgetSnapshot(date: start)
        #expect(gate.isNeeded(snapshot, at: start))
        gate.didWrite(snapshot, at: start)
        snapshot.date = start.addingTimeInterval(30)
        #expect(!gate.isNeeded(snapshot, at: start.addingTimeInterval(30)))
        snapshot.gitSelected = "/tmp/repo"
        #expect(gate.isNeeded(snapshot, at: start.addingTimeInterval(31)))
    }

    @Test func anOldFileIsRewrittenEvenIfNothingChanged() {
        var gate = SnapshotWriteGate(refreshAfter: 900)
        let start = Date(timeIntervalSince1970: 1000)
        let snapshot = WidgetSnapshot(date: start)
        gate.didWrite(snapshot, at: start)
        #expect(gate.isNeeded(snapshot, at: start.addingTimeInterval(901)))
    }
}

struct PanelDemandTests {
    @Test func aSystemPanelAsksOnlyForItsOwnReadings() {
        let cpu = PanelDemand.module(.cpu)
        #expect(cpu.isOpen && !cpu.isFull)
        #expect(cpu.readings.cpu && cpu.readings.liveApps)
        #expect(!cpu.readings.gpu && !cpu.readings.disk && !cpu.readings.network && !cpu.readings.memory)
        let gpu = PanelDemand.module(.gpu)
        #expect(gpu.readings.gpu && !gpu.readings.cpu)
        #expect(PanelDemand.module(.sensors).readings.sensorDetail == .live)
        #expect(!PanelDemand.module(.calculator).readings.cpu)
    }

    @Test func anyOtherPanelKeepsEverythingOn() {
        #expect(PanelDemand.module(.weather) == .full)
        #expect(PanelDemand.module(.git) == .full)
    }

    @Test func twoPanelsAndTheHubCombine() {
        let both = PanelDemand.module(.cpu).union(.module(.gpu))
        #expect(both.readings.cpu && both.readings.gpu && !both.isFull)
        #expect(PanelDemand.module(.cpu).union(.module(.weather)) == .full)
        #expect(PanelDemand.none.union(.module(.disk)) == .module(.disk))
        #expect(PanelDemand.hub(modules: [.cpu, .gpu, .network]) == .full)
        #expect(PanelDemand.hub(modules: [.cpu, .gpu]).readings.gpu)
        #expect(PanelDemand.none.isOpen == false)
    }
}

struct DockPresetNextStartTests {
    @Test func nextStartIsTheFirstRuleStartAfterNow() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(secondsFromGMT: 0))
        // 2026-01-05 is a Monday (weekday 2).
        let monday9 = Date(timeIntervalSince1970: 1_767_603_600)
        let rule = DockPresetRule(presetID: "work", weekdays: [2], minute: 600)
        let next = DockPresetSchedule.nextStart(after: monday9, rules: [rule], calendar: calendar)
        #expect(next == monday9.addingTimeInterval(3600))
        let after = DockPresetSchedule.nextStart(
            after: monday9.addingTimeInterval(7200),
            rules: [rule],
            calendar: calendar
        )
        #expect(after == monday9.addingTimeInterval(7 * 86400 + 3600))
    }
}

struct ProxyProbePacingTests {
    @Test func aHealthyProxyIsProbedSlowlyWithToleranceAndADownOneQuickly() {
        let healthy = ProxyWatcher.wait(afterReachable: true, healthy: .seconds(3), fast: .seconds(1))
        #expect(healthy.interval == .seconds(3))
        #expect(healthy.tolerance > .zero)
        let down = ProxyWatcher.wait(afterReachable: false, healthy: .seconds(3), fast: .seconds(1))
        #expect(down.interval == .seconds(1))
    }
}
