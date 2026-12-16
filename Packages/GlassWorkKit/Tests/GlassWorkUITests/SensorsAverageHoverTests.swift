import Foundation
@testable import GlassWorkCore
@testable import GlassWorkUI
import Testing

/// The average temperature tiles with the cursor on one: zone, hottest sensor and session peak.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct SensorsAverageHoverSnapshotTests {
    private static func sample(step: Int) -> SensorSample {
        let wave = sin(Double(step) / 5)
        return SensorSample(
            readings: [
                SensorReading(key: "Tp01", group: .cpuPerformance, celsius: 62 + 8 * wave),
                SensorReading(key: "Tp09", group: .cpuPerformance, celsius: 58 + 3 * wave),
                SensorReading(key: "Tg0f", group: .gpu, celsius: 45 + Double(step) / 4),
            ],
            fans: []
        )
    }

    private static var tracker: SensorTracker {
        var tracker = SensorTracker()
        for step in 0 ..< 40 {
            tracker.apply(
                sample(step: step),
                groups: Set(SensorGroup.allCases),
                at: sampleNow.addingTimeInterval(Double(step - 40) * 5)
            )
        }
        return tracker
    }

    @Test(arguments: [false, true])
    func averageTileHover(dark: Bool) {
        let view = SensorsPanelContent(
            sample: Self.sample(step: 39), tracker: Self.tracker, groups: [.cpuPerformance, .gpu],
            hoveredAverage: loc("avg CPU"), now: sampleNow
        )
        assertPanel(view, dark: dark, name: "sensors-average-hover")
    }
}

struct TemperatureHoverTests {
    @Test func rowsNameZoneHottestAndPeak() {
        let rows = TemperatureHover.rows(celsius: 65, hottest: 71, peak: 84)
        #expect(rows.map(\.title) == [loc("Zone"), loc("Hottest"), loc("Peak")])
        #expect(rows[0].value == TemperatureZone.warm.title)
        #expect(rows[2].value == Format.temperature(84))
    }

    @Test func noReadingHasNoRows() {
        #expect(TemperatureHover.rows(celsius: nil, hottest: 71, peak: 84).isEmpty)
        #expect(TemperatureHover.rows(celsius: 40, hottest: nil, peak: nil).count == 1)
    }
}
