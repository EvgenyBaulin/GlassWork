import Foundation
@testable import GlassWorkCore
import Testing

struct MemoryPressureTests {
    @Test(arguments: [0, 25, 70, 100])
    func invertsAvailablePercentage(available: Int) {
        let sample = MemoryPressureSample(availablePercent: available, level: 1)
        #expect(sample.percentage == Double(100 - available))
    }

    @Test(arguments: [Int.min, -1, 101, Int.max])
    func clampsBeforeSubtracting(available: Int) {
        let sample = MemoryPressureSample(availablePercent: available, level: 1)
        #expect(sample.percentage == (available < 0 ? 100 : 0))
    }

    @Test(arguments: [1, 2, 4, 0, 3])
    func mapsKernelLevel(level: Int) {
        let sample = MemoryPressureSample(availablePercent: 70, level: level)
        let expected: MemoryPressure = level == 4 ? .critical : level == 2 ? .warning : .normal
        #expect(sample.level == expected)
        #expect(sample.percentage == 30)
    }
}

@MainActor
struct WidgetMetricHistoryTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func reading(available: Int = 70) -> Sampler.Reading {
        var reading = Sampler.Reading()
        reading.memory = MemorySample(
            total: 100, app: 60, wired: 10, compressed: 10, cached: 10, free: 10,
            swapUsed: 0, swapTotal: 0, pressure: .normal
        )
        reading.memoryPressure = MemoryPressureSample(availablePercent: available, level: 1)
        reading.sensors = SensorSample(readings: [
            SensorReading(key: "Tp01", group: .cpuPerformance, celsius: 50),
            SensorReading(key: "Tg01", group: .gpu, celsius: 65),
        ], fans: [])
        return reading
    }

    @Test func newHistoriesSurviveSnapshotCoding() throws {
        var snapshot = WidgetSnapshot(date: start)
        snapshot.memoryHistory = [.init(date: start, value: 0.8)]
        snapshot.memoryPressureHistory = [.init(date: start, value: 0.3)]
        snapshot.temperatureHistory = [.init(date: start, value: 50)]

        let data = try JSONEncoder().encode(snapshot)
        let decoded = try JSONDecoder().decode(WidgetSnapshot.self, from: data)

        #expect(decoded == snapshot)
        #expect(decoded.memoryPressureHistory?.first?.value == 0.3)
        #expect(decoded.temperatureHistory?.first?.value == 50)
    }

    @Test func olderSnapshotsWithoutNewKeysStillDecode() throws {
        var snapshot = WidgetSnapshot(date: start)
        snapshot.memoryHistory = [.init(date: start, value: 0.8)]
        let data = try JSONEncoder().encode(snapshot)
        let fields = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(fields["memoryPressureHistory"] == nil)
        #expect(fields["temperatureHistory"] == nil)

        let decoded = try JSONDecoder().decode(WidgetSnapshot.self, from: data)

        #expect(decoded.memoryPressureHistory == nil)
        #expect(decoded.temperatureHistory == nil)
        #expect(decoded.memoryHistory == snapshot.memoryHistory)
    }

    @Test func exportsPressureAndTemperatureWithTheSameCadenceAndRetention() throws {
        let monitor = SystemMonitor()
        for step in 0 ... 1900 {
            monitor.apply(reading(), at: start.addingTimeInterval(Double(step) * 2))
        }
        let now = start.addingTimeInterval(3800)
        let snapshot = monitor.widgetSnapshot(for: [.macHealth, .temperature], at: now)
        let pressure = try #require(snapshot.memoryPressureHistory)
        let memory = try #require(snapshot.memoryHistory)
        let temperature = try #require(snapshot.temperatureHistory)

        #expect(pressure.count == 360)
        #expect(pressure.map(\.date) == memory.map(\.date))
        #expect(pressure.map(\.date) == temperature.map(\.date))
        #expect(pressure.allSatisfy { abs($0.value - 0.3) < 0.0001 })
        #expect(memory.allSatisfy { abs($0.value - 0.8) < 0.0001 })
        #expect(temperature.allSatisfy { $0.value == 50 })
        #expect(pressure.allSatisfy { now.timeIntervalSince($0.date) <= 3600 })
        for range in TieredHistory.Range.allCases {
            let expected = monitor.histories[.memory]?.points(in: range, now: now).map(\.date)
            #expect(monitor.histories[.memoryPressure]?.points(in: range, now: now).map(\.date) == expected)
        }
    }

    @Test func historiesAreExportedOnlyForTheirWidgets() {
        let monitor = SystemMonitor()
        monitor.apply(reading(), at: start)
        monitor.apply(reading(), at: start.addingTimeInterval(10))
        let now = start.addingTimeInterval(10)
        let clock = monitor.widgetSnapshot(for: [.clock], at: now)
        let health = monitor.widgetSnapshot(for: [.macHealth], at: now)
        let temperature = monitor.widgetSnapshot(for: [.temperature], at: now)

        #expect(clock.memoryPressureHistory == nil)
        #expect(clock.temperatureHistory == nil)
        #expect(health.memoryPressureHistory?.isEmpty == false)
        #expect(health.temperatureHistory == nil)
        #expect(temperature.temperatureHistory?.isEmpty == false)
        #expect(temperature.memoryPressureHistory == nil)
    }

    @Test func failedReadingsDoNotInventZeroes() {
        let monitor = SystemMonitor()
        monitor.apply(reading(), at: start)
        monitor.apply(Sampler.Reading(), at: start.addingTimeInterval(2))

        #expect(monitor.histories[.memoryPressure]?.latest == 0.3)
        #expect(monitor.histories[.temperature]?.latest == 50)
        #expect(monitor.histories[.memoryPressure]?.points(in: .minute, now: start).count == 1)
        #expect(monitor.histories[.temperature]?.points(in: .minute, now: start).count == 1)
    }

    @Test func temperatureHistoryFollowsTheSelectedSourceAndResetsWhenItChanges() {
        let monitor = SystemMonitor()
        monitor.apply(reading(), at: start)
        monitor.temperatureSource = .averageGPU
        #expect(monitor.histories[.temperature] == nil)
        monitor.apply(reading(), at: start.addingTimeInterval(10))
        monitor.apply(reading(), at: start.addingTimeInterval(20))
        #expect(monitor.histories[.temperature]?.latest == 65)
    }

    /// The widget's figure is the CPU average, so a history of another sensor is not drawn beside it.
    @Test func theWidgetGetsNoHistoryOfAnotherSensor() {
        let monitor = SystemMonitor()
        monitor.temperatureSource = .averageGPU
        monitor.apply(reading(), at: start)
        let snapshot = monitor.widgetSnapshot(for: [.temperature], at: start)
        #expect(snapshot.temperatureHistory == nil)
    }
}
