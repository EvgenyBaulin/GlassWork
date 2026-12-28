import Foundation
@testable import GlassWorkCore
import Testing

struct AppLoadHistoryTests {
    private func date(_ seconds: Double) -> Date { Date(timeIntervalSince1970: seconds) }
    private func app(_ cpu: Double, id: String = "a") -> AppUsage {
        AppUsage(id: id, pid: 1, name: id, cpu: cpu, memory: 0)
    }

    @Test
    func weightsByElapsedTimeAndKeepsOneCoreMeaning() throws {
        var history = AppLoadHistory()
        history.record([app(200)], seconds: 5, at: date(5))
        history.record([app(0)], seconds: 55, at: date(60))
        let result = history.result(over: .minute, at: date(60))
        let cpu1 = try #require(result.apps.first).cpu
        #expect(abs(cpu1 - 1000 / 60) < 0.001)
        #expect(result.coveredSeconds == 60)
    }

    @Test
    func shorterWindowAndNoLifetimeTimeOnFirstRead() throws {
        var history = AppLoadHistory()
        history.record([app(900)], seconds: nil, at: date(0))
        #expect(history.result(over: .day, at: date(0)).apps.isEmpty)
        history.record([app(50)], seconds: 10, at: date(10))
        let result = history.result(over: .day, at: date(10))
        #expect(result.coveredSeconds == 10)
        #expect(try #require(result.apps.first).cpu == 50)
    }

    @Test
    func minuteAndHalfHourEdgesConserveCPUSeconds() throws {
        var history = AppLoadHistory()
        for end in stride(from: 60, through: 7200, by: 60) {
            history.record([app(end <= 3600 ? 100 : 50)], seconds: 60, at: date(Double(end)))
        }
        let cpu2 = try #require(history.result(over: .hour, at: date(7200)).apps.first).cpu
        #expect(abs(cpu2 - 50) < 0.001)
        let cpu3 = try #require(history.result(over: .day, at: date(7200)).apps.first).cpu
        #expect(abs(cpu3 - 75) < 0.001)
        #expect(history.bucketCount <= 110)
    }

    @Test
    func splitsSamplesAcrossBucketEdges() throws {
        var history = AppLoadHistory()
        history.record([app(100)], seconds: 20, at: date(1810))
        #expect(try #require(history.result(over: .day, at: date(1810)).apps.first).cpu == 100)
        // One read for the last hour, two half-hour buckets for the day.
        #expect(history.bucketCount == 3)
    }

    @Test
    func anHourOfLiveReadsStaysSmall() {
        var history = AppLoadHistory()
        let apps = (0 ..< 30).map { app(2, id: String($0)) }
        for end in stride(from: 5, through: 2 * 3600, by: 5) {
            history.record(apps, seconds: 5, at: date(Double(end)))
        }
        // Reads every 5 s while the page is open: one hour of them plus the day's buckets, well under 1 MB.
        #expect(history.entryCount * 8 < 400_000)
        let cpu = history.result(over: .fiveMinutes, at: date(7200)).apps.first?.cpu ?? 0
        #expect(abs(cpu - 2) < 0.001)
    }

    @Test
    func exitedAppsRemainUntilTheirTimeExpiresAndZeroAppsAreDropped() throws {
        var history = AppLoadHistory()
        history.record([app(100), app(0, id: "idle")], seconds: 60, at: date(60))
        history.record([], seconds: 60, at: date(120))
        #expect(history.result(over: .minute, at: date(120)).apps.isEmpty)
        #expect(try #require(history.result(over: .day, at: date(120)).apps.first).cpu == 50)
        #expect(history.appCount == 1)
        history.record([], seconds: 60, at: date(90000))
        #expect(history.appCount == 0)
        #expect(history.entryCount == 0)
    }

    @Test
    func pausesAndDuplicateSamplesDoNotImportCPU() throws {
        var history = AppLoadHistory()
        history.record([app(100)], seconds: 60, at: date(60))
        history.record([app(900)], seconds: 60, at: date(60))
        history.record([app(900)], seconds: nil, at: date(120))
        history.record([app(0)], seconds: 60, at: date(180))
        let cpu4 = try #require(history.result(over: .day, at: date(180)).apps.first).cpu
        #expect(abs(cpu4 - 100 / 3) < 0.001)
    }

    @Test
    func retentionStaysCompactAcrossSeveralDays() {
        var history = AppLoadHistory()
        let apps = (0 ..< 100).map { app(1, id: String($0)) }
        for end in stride(from: 60, through: 3 * 86400, by: 60) {
            history.record(apps, seconds: 60, at: date(Double(end)))
        }
        #expect(history.bucketCount <= 110)
        #expect(history.entryCount <= 11000)
        #expect(history.appCount == 100)
        // Two 32-bit values per entry: under 88 KB of payload for 100 continuously busy apps.
        #expect(history.entryCount * 8 < 100_000)
    }

    @Test
    func pruningDoesNotResetCoverageToTheLastActiveApp() throws {
        var history = AppLoadHistory()
        history.record([app(100)], seconds: 60, at: date(60))
        history.record([app(100)], seconds: 60, at: date(90000))
        let result = history.result(over: .day, at: date(90000))
        #expect(result.coveredSeconds == 86400)
        let cpu5 = try #require(result.apps.first).cpu
        #expect(abs(cpu5 - 60 / 86400 * 100) < 0.001)
    }

    @Test
    func changingThePeriodPreservesUnknownSettingsKeys() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "settings.json")
        try Data("{\"futureOption\":{\"enabled\":true}}".utf8).write(to: url)
        let file = SettingsFile(url: url)
        let loaded = try file.load()
        var settings = try #require(loaded)
        settings.overviewLoadPeriod = .day
        try file.save(settings)
        let data = try Data(contentsOf: url)
        let raw = try JSONSerialization.jsonObject(with: data)
        let object = try #require(raw as? [String: Any])
        #expect((object["futureOption"] as? [String: Bool])?["enabled"] == true)
        #expect(try file.load()?.overviewLoadPeriod == .day)
    }

    @Test
    func periodSettingsDecodeOldAndFutureValues() throws {
        let decoder = JSONDecoder()
        #expect(try decoder.decode(AppSettings.self, from: Data("{}".utf8)).overviewLoadPeriod == .minute)
        #expect(try decoder.decode(AppSettings.self, from: Data("{\"overviewLoadPeriod\":9}".utf8))
            .overviewLoadPeriod == .minute)
        var settings = AppSettings()
        settings.overviewLoadPeriod = .twelveHours
        #expect(try decoder.decode(AppSettings.self, from: JSONEncoder().encode(settings))
            .overviewLoadPeriod == .twelveHours)
    }
}
