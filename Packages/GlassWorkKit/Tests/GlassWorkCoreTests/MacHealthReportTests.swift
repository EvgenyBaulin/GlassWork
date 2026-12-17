import Foundation
@testable import GlassWorkCore
import Testing

struct MacHealthReportTests {
    private let now = Date(timeIntervalSince1970: 1_793_773_800)
    private let gigabyte: UInt64 = 1_073_741_824

    private func healthy() -> WidgetSnapshot {
        var snapshot = WidgetSnapshot(date: now)
        snapshot.sensors = SensorSample(
            readings: [SensorReading(key: "Tp01", group: .cpuPerformance, celsius: 47)], fans: []
        )
        snapshot.memory = MemorySample(
            total: 16 * gigabyte, app: 4 * gigabyte, wired: gigabyte, compressed: 0, cached: 0, free: gigabyte,
            swapUsed: gigabyte, swapTotal: 4 * gigabyte, pressure: .normal
        )
        snapshot.volumes = [DiskVolume(
            name: "Disk", path: "/", total: 500 * gigabyte, free: 180 * gigabyte, isInternal: true, isEjectable: false
        )]
        var battery = BatterySample(charge: 0.8, isCharging: false, isOnAC: false, minutesRemaining: nil)
        battery.health = 0.91
        battery.cycleCount = 312
        snapshot.battery = battery
        snapshot.timeMachine = TimeMachineStatus(state: .idle, lastBackup: now.addingTimeInterval(-3600))
        return snapshot
    }

    private func level(_ kind: HealthCheck.Kind, _ snapshot: WidgetSnapshot) -> HealthLevel? {
        MacHealthReport(snapshot: snapshot, now: now).checks.first { $0.kind == kind }?.level
    }

    @Test func aHealthyMacHasSixNormalChecks() {
        let report = MacHealthReport(snapshot: healthy(), now: now)
        #expect(report.checks.map(\.kind) == HealthCheck.Kind.allCases)
        #expect(report.checks.allSatisfy { $0.level == .normal })
        #expect(!report.needsAttention)
        #expect(report.advice.isEmpty)
    }

    @Test func checksWithoutDataAreLeftOut() {
        let report = MacHealthReport(snapshot: WidgetSnapshot(date: now), now: now)
        #expect(report.checks.isEmpty)
        #expect(!report.needsAttention)
    }

    @Test(arguments: [(70.0, HealthLevel.normal), (80, .elevated), (94, .elevated), (95, .high)])
    func heatFollowsTheHottestCore(celsius: Double, expected: HealthLevel) {
        var snapshot = healthy()
        snapshot.sensors = SensorSample(readings: [
            SensorReading(key: "Tp01", group: .cpuPerformance, celsius: 40),
            SensorReading(key: "Te01", group: .cpuEfficiency, celsius: celsius),
            SensorReading(key: "TH0a", group: .storage, celsius: 110),
        ], fans: [])
        #expect(level(.heat, snapshot) == expected)
    }

    @Test func heatCarriesTheFanLoadOnlyWhenFansReport() {
        var snapshot = healthy()
        func load() -> Double? {
            MacHealthReport(snapshot: snapshot, now: now).checks.first { $0.kind == .heat }?.other
        }
        #expect(load() == nil)
        snapshot.sensors?.fans = [
            FanReading(id: 0, rpm: 1500, minimum: 1200, maximum: 6000, target: 0),
            FanReading(id: 1, rpm: 3000, minimum: 1200, maximum: 6000, target: 0),
        ]
        #expect(load() == 0.5)
    }

    @Test func memoryPressureMapsToLevels() {
        var snapshot = healthy()
        snapshot.memory?.pressure = .warning
        #expect(level(.memory, snapshot) == .elevated)
        snapshot.memory?.pressure = .critical
        #expect(level(.memory, snapshot) == .high)
    }

    @Test func swapGrowsFromNormalToHigh() {
        var snapshot = healthy()
        snapshot.memory?.swapUsed = 6 * gigabyte
        #expect(level(.swap, snapshot) == .elevated)
        snapshot.memory?.swapUsed = 20 * gigabyte
        #expect(level(.swap, snapshot) == .high)
    }

    @Test func startupDiskIsJudgedByFreeShare() {
        var snapshot = healthy()
        snapshot.volumes[0].free = 80 * gigabyte
        #expect(level(.disk, snapshot) == .elevated)
        snapshot.volumes[0].free = 9 * gigabyte
        #expect(level(.disk, snapshot) == .high)
        let fill = MacHealthReport(snapshot: snapshot, now: now).checks.first { $0.kind == .disk }?.fill
        #expect(fill == 1 - 9.0 / 500.0)
    }

    @Test func batteryHealthLevelsAndNoBattery() {
        var snapshot = healthy()
        snapshot.battery?.health = 0.75
        #expect(level(.battery, snapshot) == .elevated)
        snapshot.battery?.health = 0.6
        #expect(level(.battery, snapshot) == .high)
        snapshot.battery = nil
        #expect(level(.battery, snapshot) == nil)
    }

    @Test func staleBackupsAreFlagged() {
        var snapshot = healthy()
        snapshot.timeMachine?.lastBackup = now.addingTimeInterval(-9 * 86400)
        #expect(level(.timeMachine, snapshot) == .elevated)
        snapshot.timeMachine?.lastBackup = now.addingTimeInterval(-40 * 86400)
        #expect(level(.timeMachine, snapshot) == .high)
        snapshot.timeMachine = TimeMachineStatus(state: .notConfigured)
        #expect(level(.timeMachine, snapshot) == nil)
    }

    @Test func flaggedChecksComeWorstFirstWithAdviceOnce() {
        var snapshot = healthy()
        snapshot.memory?.pressure = .critical
        snapshot.memory?.swapUsed = 6 * gigabyte
        snapshot.volumes[0].free = 9 * gigabyte
        let report = MacHealthReport(snapshot: snapshot, now: now)
        #expect(report.flagged.map(\.level) == [.high, .high, .elevated])
        #expect(report.needsAttention)
        #expect(report.advice == [.restart, .freeDiskSpace])
    }

    @Test func olderSnapshotsWithoutNewFieldsStillDecode() throws {
        let data = try JSONEncoder().encode(WidgetSnapshot(date: now))
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["memoryHistory"] == nil)
        let decoded = try JSONDecoder().decode(WidgetSnapshot.self, from: data)
        #expect(decoded.memoryHistory == nil)
    }
}
