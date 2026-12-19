import Foundation
@testable import GlassWorkCore
import Testing

@MainActor
struct DeviceReadStateTests {
    private func makeMonitor() -> SystemMonitor {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        return SystemMonitor(everyday: EverydayStore(store: SnapshotStore(directory: folder)))
    }

    @Test func aReadThatNeverAnswersEndsAsNoDevices() async {
        let monitor = makeMonitor()
        monitor.deviceReadTimeout = 0.1
        monitor.deviceReader = {
            try? await Task.sleep(for: .seconds(60))
            return []
        }
        #expect(!monitor.hasReadDevices)
        await monitor.readDevices()
        #expect(monitor.hasReadDevices)
        #expect(monitor.deviceBatteries.isEmpty)
    }

    @Test func aReadThatIgnoresCancellationStillEndsOnTime() async {
        let monitor = makeMonitor()
        monitor.deviceReadTimeout = 0.1
        // The reader blocks until the test releases it, so the read can only end through the deadline.
        // No wall-clock assertion: a busy main actor in a parallel test run delays the resume, not the deadline.
        let gate = DispatchSemaphore(value: 0)
        monitor.deviceReader = {
            blockUntilSignalled(gate)
            return [DeviceBattery(name: "Late", kind: .keyboard, charge: 1)]
        }
        await monitor.readDevices()
        gate.signal()
        #expect(monitor.hasReadDevices)
        #expect(monitor.deviceBatteries.isEmpty)
    }

    @Test func aReadThatAnswersShowsTheDevices() async {
        let monitor = makeMonitor()
        monitor.deviceReader = { [DeviceBattery(name: "Keyboard", kind: .keyboard, charge: 0.5)] }
        await monitor.readDevices()
        #expect(monitor.hasReadDevices)
        #expect(monitor.deviceBatteries.map(\.name) == ["Keyboard"])
    }
}

/// Stands in for a blocking system call that ignores task cancellation.
private func blockUntilSignalled(_ gate: DispatchSemaphore) {
    gate.wait()
}

struct AsyncTimeoutTests {
    @Test func returnsTheResultInTime() async {
        #expect(await AsyncTimeout.run(after: 5) { 7 } == 7)
    }

    @Test func returnsNilAfterTheDeadline() async {
        let result: Int? = await AsyncTimeout.run(after: 0.1) {
            try? await Task.sleep(for: .seconds(30))
            return 1
        }
        #expect(result == nil)
    }
}
