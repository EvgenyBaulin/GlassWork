import Foundation
@testable import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing
import WidgetKit

/// Mac Health in both verdicts. Pixel snapshots run locally only.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct MacHealthSnapshotTests {
    private static let gigabyte: UInt64 = 1_000_000_000

    private static func base() -> WidgetSnapshot {
        var snapshot = WidgetSnapshot(date: sampleNow.addingTimeInterval(-60))
        snapshot.bootTime = sampleNow.addingTimeInterval(-(3 * 86400 + 4 * 3600 + 20 * 60))
        snapshot.sensors = SensorSample(
            readings: [SensorReading(key: "Tp01", group: .cpuPerformance, celsius: 47)],
            fans: [FanReading(id: 0, rpm: 1500, minimum: 1200, maximum: 6000, target: 0)]
        )
        snapshot.battery = {
            var battery = BatterySample(charge: 0.8, isCharging: false, isOnAC: false, minutesRemaining: nil)
            battery.health = 0.91
            battery.cycleCount = 312
            return battery
        }()
        snapshot.memory = MemorySample(
            total: 16 * gigabyte, app: 6 * gigabyte, wired: 2 * gigabyte, compressed: gigabyte, cached: 0, free: 0,
            swapUsed: 1_200_000_000, swapTotal: 4 * gigabyte, pressure: .normal
        )
        snapshot.volumes = [DiskVolume(
            name: "Disk", path: "/", total: 494 * gigabyte, free: 182 * gigabyte, isInternal: true, isEjectable: false
        )]
        snapshot.timeMachine = TimeMachineStatus(state: .idle, lastBackup: sampleNow.addingTimeInterval(-3600))
        snapshot.memoryHistory = samplePoints(count: 60, step: 60, base: 0.55, swing: 0.02)
        return snapshot
    }

    static var healthy: WidgetSnapshot {
        base()
    }

    static var attention: WidgetSnapshot {
        var snapshot = base()
        snapshot.bootTime = sampleNow.addingTimeInterval(-(23 * 86400 + 6 * 3600))
        snapshot.sensors = SensorSample(
            readings: [SensorReading(key: "Tp01", group: .cpuPerformance, celsius: 84)],
            fans: [FanReading(id: 0, rpm: 5000, minimum: 1200, maximum: 6000, target: 0)]
        )
        snapshot.memory?.pressure = .critical
        snapshot.memory?.swapUsed = 6_800_000_000
        snapshot.volumes[0].free = 9 * gigabyte
        snapshot.timeMachine?.lastBackup = sampleNow.addingTimeInterval(-9 * 86400)
        snapshot.memoryHistory = (0 ..< 60).map {
            let date = sampleNow.addingTimeInterval(Double($0 - 60) * 60)
            return History<Double>.Point(date: date, value: 0.6 + Double($0) * 0.005)
        }
        return snapshot
    }

    @Test(arguments: WidgetSize.allCases)
    func healthyInBothAppearances(size: WidgetSize) {
        for dark in [true, false] {
            widgetSnapshot(
                WidgetFace(kind: .macHealth, size: size, snapshot: Self.healthy, now: sampleNow),
                size: size,
                dark: dark,
                named: "healthy-\(size.rawValue)-\(dark ? "dark" : "light")"
            )
        }
    }

    @Test(arguments: WidgetSize.allCases)
    func needsAttention(size: WidgetSize) {
        widgetSnapshot(
            WidgetFace(kind: .macHealth, size: size, snapshot: Self.attention, now: sampleNow),
            size: size,
            dark: true,
            named: "attention-\(size.rawValue)"
        )
    }

    @Test func pressureChartHovered() {
        let hover = sampleNow.addingTimeInterval(-1800)
        widgetSnapshot(
            MacHealthWidget(size: .extraLarge, snapshot: Self.attention, now: sampleNow, chartHover: hover),
            size: .extraLarge,
            dark: true,
            named: "hover-xl"
        )
    }
}
