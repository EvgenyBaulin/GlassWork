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
        monitor.deviceReader = {
            usleep(3_000_000)
            return []
        }
        let start = Date()
        await monitor.readDevices()
        #expect(monitor.hasReadDevices)
        #expect(Date().timeIntervalSince(start) < 2.5)
    }

    @Test func aReadThatAnswersShowsTheDevices() async {
        let monitor = makeMonitor()
        monitor.deviceReader = { [DeviceBattery(name: "Keyboard", kind: .keyboard, charge: 0.5)] }
        await monitor.readDevices()
        #expect(monitor.hasReadDevices)
        #expect(monitor.deviceBatteries.map(\.name) == ["Keyboard"])
    }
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
