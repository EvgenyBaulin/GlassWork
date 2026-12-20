import Foundation
@testable import GlassWorkCore
@testable import GlassWorkUI
import Observation
import SwiftUI
import Synchronization
import Testing

@MainActor
struct WindowVisibilityTests {
    @Test func fastReadingsDoNotInvalidateTheAppsPageRoot() {
        let monitor = SystemMonitor()
        let invalidated = Mutex(false)
        withObservationTracking {
            _ = AppsSection(monitor: monitor) { _ in }.body
        } onChange: {
            invalidated.withLock { $0 = true }
        }
        var reading = Sampler.Reading()
        reading.cpu = CPUSample(total: 0.1, user: 0.05, system: 0.05, idle: 0.9, cores: [0.1])
        monitor.apply(reading, at: reading.date)
        monitor.apps.show([AppUsage(id: "sample", pid: 100_001, name: "Sample", cpu: 1, memory: 100)])
        #expect(!invalidated.withLock { $0 })
    }

    @Test func coveredListUnsubscribesFromBackgroundSamplesAndCatchesUpWhenShown() {
        let store = AppUsageStore()
        let readings = WindowReadings<[AppUsage]>()
        let first = AppUsage(id: "sample", pid: 100_001, name: "Sample", cpu: 1, memory: 100)
        var latest = first
        latest.cpu = 2
        store.show([first])
        #expect(readings.value(isVisible: true) { store.apps } == [first])

        let invalidated = Mutex(false)
        withObservationTracking {
            #expect(readings.value(isVisible: false) { store.apps } == [first])
        } onChange: {
            invalidated.withLock { $0 = true }
        }
        store.show([latest])
        #expect(!invalidated.withLock { $0 })
        #expect(readings.value(isVisible: false) { store.apps } == [first])
        #expect(readings.value(isVisible: true) { store.apps } == [latest])

        withObservationTracking {
            _ = readings.value(isVisible: true) { store.apps }
        } onChange: {
            invalidated.withLock { $0 = true }
        }
        store.show([first])
        #expect(invalidated.withLock { $0 })
    }

    @Test func aWindowInitiallyHiddenReadsOnlyOnce() {
        let readings = WindowReadings<Int>()
        var reads = 0
        for _ in 0 ..< 10 {
            #expect(readings.value(isVisible: false) { reads += 1; return reads } == 1)
        }
        #expect(reads == 1)
        #expect(readings.value(isVisible: true) { reads += 1; return reads } == 2)
    }

    @Test func hiddenTimelinesHaveNoFutureTicksAndResumeAtTheCurrentTime() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        for interval in [1.0, 3600] {
            let stopped = VisibleTimelineSchedule(isVisible: false, interval: interval)
            #expect(Array(stopped.entries(from: start, mode: .normal)) == [start])
            let reopened = start.addingTimeInterval(600)
            let running = VisibleTimelineSchedule(isVisible: true, interval: interval)
            #expect(Array(running.entries(from: reopened, mode: .normal).prefix(3)) == [
                reopened, reopened.addingTimeInterval(interval), reopened.addingTimeInterval(2 * interval),
            ])
        }
    }
}
