import Foundation
@testable import GlassWorkCore
import Testing

struct TopAppsAveragingTests {
    private let start = Date(timeIntervalSince1970: 1000)

    private func app(_ id: String = "editor", pid: Int32 = 1, cpu: Double, memory: UInt64 = 100) -> AppUsage {
        AppUsage(id: id, pid: pid, name: id, cpu: cpu, memory: memory)
    }

    @Test func nowKeepsTheCurrentSample() {
        var averages = AppUsageAverages()
        averages.record([app(cpu: 90)], hasCPU: true, at: start)
        let current = [app(cpu: 10, memory: 300)]
        averages.record(current, hasCPU: true, at: start.addingTimeInterval(10))
        #expect(averages.averaged(current, over: .now, at: start.addingTimeInterval(10)) == current)
    }

    @Test(arguments: [TopAppsAverage.oneMinute, .fiveMinutes])
    func meansUseAvailableSamplesAndRankBothMetrics(window: TopAppsAverage) throws {
        var averages = AppUsageAverages()
        averages.record([
            app(cpu: 90, memory: 900), app("browser", pid: 2, cpu: 20, memory: 200),
        ], hasCPU: true, at: start)
        let current = [app(cpu: 10, memory: 100), app("browser", pid: 2, cpu: 40, memory: 400)]
        let date = start.addingTimeInterval(7)
        averages.record(current, hasCPU: true, at: date)
        let means = averages.averaged(current, over: window, at: date)
        let editor = try #require(means.first { $0.id == "editor" })
        #expect(editor.cpu == 50)
        #expect(editor.memory == 500)

        var snapshot = WidgetSnapshot(date: date)
        snapshot.apps = current.map { ProcessUsage(pid: $0.pid, name: $0.name, cpu: $0.cpu, memory: $0.memory) }
        snapshot.topAppsAverages = means.map {
            ProcessUsage(pid: $0.pid, name: $0.name, cpu: $0.cpu, memory: $0.memory)
        }
        for ranking in TopAppsRanking.allCases {
            #expect(TopAppsOptions(ranking: ranking).ranked(snapshot, limit: 1).first?.name == "browser")
            let options = TopAppsOptions(ranking: ranking, averageOver: window)
            #expect(options.ranked(snapshot, limit: 1).first?.name == "editor")
        }
    }

    @Test(arguments: [TopAppsAverage.oneMinute, .fiveMinutes])
    func includesTheBoundaryAndExcludesOlderAndFutureSamples(window: TopAppsAverage) throws {
        var averages = AppUsageAverages()
        averages.record([app(cpu: 999)], hasCPU: true, at: start.addingTimeInterval(-0.001))
        averages.record([app(cpu: 20)], hasCPU: true, at: start)
        let date = start.addingTimeInterval(window.duration)
        let current = [app(cpu: 40)]
        averages.record(current, hasCPU: true, at: date)
        averages.record([app(cpu: 999)], hasCPU: true, at: date.addingTimeInterval(0.001))
        let mean = try #require(averages.averaged(current, over: window, at: date).first)
        #expect(mean.cpu == 30)
        #expect(averages.averaged(current, over: window, at: date.addingTimeInterval(301)).isEmpty)
    }

    @Test func windowsUseDifferentSamples() throws {
        var averages = AppUsageAverages()
        averages.record([app(cpu: 90)], hasCPU: true, at: start)
        let current = [app(cpu: 10)]
        let date = start.addingTimeInterval(61)
        averages.record(current, hasCPU: true, at: date)
        #expect(try #require(averages.averaged(current, over: .oneMinute, at: date).first).cpu == 10)
        #expect(try #require(averages.averaged(current, over: .fiveMinutes, at: date).first).cpu == 50)
    }

    @Test func ringsHaveAFixedCapacity() throws {
        var averages = AppUsageAverages()
        for index in 0 ..< 400 {
            averages.record([app(cpu: Double(index))], hasCPU: true, at: start.addingTimeInterval(Double(index) / 10))
        }
        let result = averages.averaged([app(cpu: 399)], over: .fiveMinutes, at: start.addingTimeInterval(40))
        #expect(try #require(result.first).cpu == 249)
    }

    @Test func quittingDropsSamplesAndRelaunchStartsFresh() throws {
        var averages = AppUsageAverages()
        let current = [app(cpu: 90)]
        averages.record(current, hasCPU: true, at: start)
        averages.record([], hasCPU: true, at: start.addingTimeInterval(1))
        #expect(averages.averaged(current, over: .fiveMinutes, at: start).isEmpty)
        let relaunched = [app(cpu: 10)]
        averages.record(relaunched, hasCPU: true, at: start.addingTimeInterval(2))
        let result = averages.averaged(relaunched, over: .fiveMinutes, at: start.addingTimeInterval(2))
        #expect(try #require(result.first).cpu == 10)
        averages.retain(pids: [])
        #expect(averages.averaged(relaunched, over: .fiveMinutes, at: start.addingTimeInterval(2)).isEmpty)
    }

    @Test func aDifferentProcessWithTheSameAppIDStartsFresh() throws {
        var averages = AppUsageAverages()
        averages.record([app(cpu: 90)], hasCPU: true, at: start)
        let relaunched = [app(pid: 2, cpu: 10)]
        let date = start.addingTimeInterval(1)
        averages.record(relaunched, hasCPU: true, at: date)
        #expect(try #require(averages.averaged(relaunched, over: .fiveMinutes, at: date).first).cpu == 10)
    }

    @Test func unavailableCPUDoesNotDiluteTheMeanButMemoryStillCounts() throws {
        var averages = AppUsageAverages()
        averages.record([app(cpu: 0, memory: 101)], hasCPU: false, at: start)
        let current = [app(cpu: 80, memory: 300)]
        let date = start.addingTimeInterval(5)
        averages.record(current, hasCPU: true, at: date)
        let result = try #require(averages.averaged(current, over: .oneMinute, at: date).first)
        #expect(result.cpu == 80)
        #expect(result.memory == 200)
    }

    @Test func oldOptionsDecodeToNow() throws {
        let data = Data(#"{"ranking":"memory","count":5}"#.utf8)
        let decoded = try JSONDecoder().decode(TopAppsOptions.self, from: data)
        #expect(decoded == TopAppsOptions(ranking: .memory, count: 5, averageOver: .now))
        #expect(TopAppsOptions(options: [:]).averageOver == .now)
        #expect(TopAppsOptions(options: [ItemOption.topAppsAverage: "invalid"]).averageOver == .now)
    }

    @Test(arguments: TopAppsAverage.allCases)
    func averagingOptionsRoundTrip(window: TopAppsAverage) throws {
        let options = TopAppsOptions(ranking: .memory, count: 8, averageOver: window)
        let decoded = try JSONDecoder().decode(TopAppsOptions.self, from: JSONEncoder().encode(options))
        #expect(decoded == options)
        #expect(TopAppsOptions(options: [ItemOption.topAppsAverage: window.rawValue]).averageOver == window)
    }
}
