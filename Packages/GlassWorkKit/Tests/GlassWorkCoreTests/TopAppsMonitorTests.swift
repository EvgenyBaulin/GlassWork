import Foundation
@testable import GlassWorkCore
import Testing

@MainActor
struct TopAppsMonitorTests {
    private let start = Date(timeIntervalSince1970: 1000)

    private func app(_ pid: Int32, cpu: Double, memory: UInt64) -> AppUsage {
        AppUsage(id: "app-\(pid)", pid: pid, name: "App \(pid)", cpu: cpu, memory: memory)
    }

    private func store(running apps: [AppUsage]) -> AppUsageStore {
        let store = AppUsageStore(reader: AppUsageReader(table: EmptyProcessTable()))
        store.running = apps.map {
            RunningAppInfo(pid: $0.pid, name: $0.name, bundleID: $0.id, path: nil, role: .regular)
        }
        return store
    }

    @Test func snapshotRanksMeansBeforeCappingCandidates() throws {
        let first = (1 ... 13).map { app(Int32($0), cpu: $0 == 13 ? 1000 : 20, memory: $0 == 13 ? 10000 : 200) }
        let current = (1 ... 13).map { app(Int32($0), cpu: 10, memory: 100) }
        let store = store(running: first)
        store.apply(AppUsageReading(apps: first, hasCPU: true), at: start)
        let date = start.addingTimeInterval(10)
        store.apply(AppUsageReading(apps: current, hasCPU: true), at: date)
        let monitor = SystemMonitor(apps: store)
        var snapshot = monitor.widgetSnapshot(for: [.topApps, .activity], at: date)
        let original = snapshot.apps
        let options = TopAppsOptions(averageOver: .oneMinute)
        monitor.addTopApps(options: options, to: &snapshot)
        #expect(snapshot.apps == original)
        #expect(snapshot.topAppsOptions == options)
        for ranking in TopAppsRanking.allCases {
            let options = TopAppsOptions(ranking: ranking, averageOver: .oneMinute)
            let top = try #require(options.ranked(snapshot, limit: 1).first)
            #expect(top.pid == 13)
            #expect(top.cpu == 505)
            #expect(top.memory == 5050)
        }
        let decoded = try JSONDecoder().decode(WidgetSnapshot.self, from: JSONEncoder().encode(snapshot))
        #expect(decoded.topAppsAverages == snapshot.topAppsAverages)
        monitor.addTopApps(options: TopAppsOptions(), to: &snapshot)
        #expect(snapshot.topAppsAverages == nil)
    }

    @Test func quittingDuringAReadCannotRestoreAnAppOrItsSamples() {
        let apps = [app(1, cpu: 90, memory: 100)]
        let store = store(running: apps)
        store.apply(AppUsageReading(apps: apps, hasCPU: false), at: start)
        #expect(store.averaged(over: .oneMinute, at: start).count == 1)
        store.running = []
        #expect(store.averaged(over: .oneMinute, at: start).isEmpty)
        store.apply(AppUsageReading(apps: apps, hasCPU: false), at: start.addingTimeInterval(1))
        #expect(store.apps.isEmpty)
        #expect(store.averaged(over: .fiveMinutes, at: start.addingTimeInterval(1)).isEmpty)
    }
}

private struct EmptyProcessTable: ProcessTable {
    func pids() -> [Int32] {
        []
    }

    func counters(of _: Int32) -> ProcessCounters? {
        nil
    }

    func facts(of pid: Int32) -> ProcessFacts {
        ProcessFacts(pid: pid, parent: 1, responsible: pid, path: nil)
    }
}
