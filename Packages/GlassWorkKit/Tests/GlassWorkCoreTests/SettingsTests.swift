import Foundation
@testable import GlassWorkCore
import Testing

@MainActor
struct SettingsTests {
    private func temporaryFile() -> SettingsFile {
        SettingsFile(
            url: FileManager.default.temporaryDirectory
                .appending(path: "GlassWorkSettings-\(UUID().uuidString)/settings.json")
        )
    }

    @Test func islandDefaultsInOldAndPartialSettings() throws {
        for json in ["{}", #"{"island":{}}"#] {
            let settings = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
            #expect(settings.island.isEnabled)
            #expect(!settings.island.expandsOnHover)
        }
        let settings = try JSONDecoder().decode(
            AppSettings.self, from: Data(#"{"island":{"isEnabled":false,"expandsOnHover":true}}"#.utf8)
        )
        #expect(!settings.island.isEnabled)
        #expect(settings.island.expandsOnHover)
        #expect(try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings)) == settings)
    }

    @Test func islandPreservesUnknownNestedSettingsOnSave() throws {
        let file = temporaryFile()
        defer { try? FileManager.default.removeItem(at: file.url.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(
            at: file.url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data(#"{"island":{"futureOption":42,"expandsOnHover":true}}"#.utf8).write(to: file.url)
        var settings = try #require(try file.load())
        settings.island.isEnabled = false
        try file.save(settings)
        let object = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file.url)) as? [String: Any])
        let island = try #require(object["island"] as? [String: Any])
        #expect(island["futureOption"] as? Int == 42)
        #expect(island["isEnabled"] as? Bool == false)
        #expect(island["expandsOnHover"] as? Bool == true)
    }

    @Test func defaultsPutThreeModulesInTheMenuBar() {
        let enabled = AppSettings().modules.filter { $0.mode == .menuBar }.map(\.id)
        #expect(enabled == [.overview, .cpu, .memory])
        #expect(AppSettings().modules.count == ModuleID.allCases.count)
    }

    @Test func roundTripsThroughTheFile() throws {
        let file = temporaryFile()
        var settings = AppSettings()
        settings.update(.gpu) { $0.mode = .menuBar }
        settings.numberStyle = .precise

        try file.save(settings)

        #expect(try file.load() == settings)
    }

    @Test func keepsUnknownKeysOnSave() throws {
        let file = temporaryFile()
        try FileManager.default.createDirectory(
            at: file.url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data(#"{"futureKey": 1, "hiding": {"futureNested": true}}"#.utf8).write(to: file.url)

        try file.save(AppSettings())

        let object = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file.url)) as? [String: Any])
        #expect(object["futureKey"] as? Int == 1)
        let hiding = try #require(object["hiding"] as? [String: Any])
        #expect(hiding["futureNested"] as? Bool == true)
        #expect(hiding["autoHideSeconds"] as? Int == 10)
    }

    @Test func fillsInModulesMissingFromAnOlderFile() throws {
        let json = #"{"modules": [{"id": "cpu", "mode": "off", "style": "figure", "options": {}},"#
            + #" {"id": "fromTheFuture", "mode": "off", "style": "figure", "options": {}}]}"#
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))

        #expect(settings.module(.cpu)?.mode == .off)
        #expect(settings.modules.first?.id == .cpu)
        #expect(settings.modules.count == ModuleID.allCases.count)
    }

    @Test func storeSavesChanges() async throws {
        let file = temporaryFile()
        let store = SettingsStore(file: file)

        store.update { $0.update(.disk) { $0.mode = .menuBar } }

        await store.flush()
        #expect(try file.load()?.module(.disk)?.mode == .menuBar)
    }
}

@MainActor
struct FormatTests {
    @Test func formatsPercent() {
        #expect(Format.percent(0.234) == "23%")
        #expect(Format.percent(0.234, style: .precise) == "23.4%")
    }

    @Test func formatsBytes() {
        #expect(Format.bytes(1_230_000_000) == "1.2G")
        #expect(Format.bytes(214_000_000_000) == "214G")
        #expect(Format.bytes(1_230_000_000, style: .precise) == "1.23 GB")
    }

    @Test func formatsRates() {
        #expect(Format.rate(12_400_000) == "12M/s")
        #expect(Format.rate(2_400_000, style: .precise) == "2.4 MB/s")
    }
}

struct HistoryTests {
    @Test func dropsOldestWhenFull() {
        var history = History<Int>(capacity: 3)
        for value in 1 ... 5 {
            history.append(value, at: Date(timeIntervalSince1970: Double(value)))
        }
        #expect(history.points.map(\.value) == [3, 4, 5])
        #expect(history.latest?.value == 5)
    }

    @Test func tiersAverageIntoCoarserRanges() {
        var history = TieredHistory()
        let start = Date(timeIntervalSince1970: 1000)
        for second in stride(from: 0, through: 12, by: 2) {
            history.append(Double(second), at: start.addingTimeInterval(Double(second)))
        }
        let now = start.addingTimeInterval(12)
        #expect(history.points(in: .minute, now: now).count == 7)
        #expect(history.points(in: .hour, now: now).map(\.value) == [5])
    }
}

struct ThresholdTests {
    private func battery(_ charge: Double, charging: Bool = false) -> BatterySample {
        BatterySample(
            charge: charge, isCharging: charging, isOnAC: charging, minutesRemaining: nil,
            health: nil, cycleCount: nil, temperature: nil, adapterWatts: nil
        )
    }

    @Test func firesOncePerCrossing() {
        var tracker = ThresholdTracker()
        let settings = AlertSettings()

        #expect(tracker.update(battery: battery(0.2), averageCPU: nil, settings: settings).isEmpty)
        #expect(tracker.update(battery: battery(0.1), averageCPU: nil, settings: settings) == [.lowBattery])
        #expect(tracker.update(battery: battery(0.09), averageCPU: nil, settings: settings).isEmpty)
    }

    @Test func rearmsOnlyAfterRecovering() {
        var tracker = ThresholdTracker()
        let settings = AlertSettings()

        #expect(tracker.update(battery: nil, averageCPU: 96, settings: settings) == [.highTemperature])
        #expect(tracker.update(battery: nil, averageCPU: 92, settings: settings).isEmpty)
        #expect(tracker.update(battery: nil, averageCPU: 96, settings: settings).isEmpty)
        #expect(tracker.update(battery: nil, averageCPU: 80, settings: settings).isEmpty)
        #expect(tracker.update(battery: nil, averageCPU: 96, settings: settings) == [.highTemperature])
    }

    @Test func chargingBatteryNeverAlerts() {
        var tracker = ThresholdTracker()
        let fired = tracker.update(battery: battery(0.05, charging: true), averageCPU: nil, settings: AlertSettings())
        #expect(fired.isEmpty)
    }
}

@MainActor
struct UndoAndBackupTests {
    private func store() -> SettingsStore {
        SettingsStore(file: SettingsFile(
            url: FileManager.default.temporaryDirectory
                .appending(path: "GlassWorkUndo-\(UUID().uuidString)/settings.json")
        ))
    }

    @Test func undoRestoresThePreviousSettings() {
        let store = store()
        store.update { $0.numberStyle = .precise }
        store.undo()
        #expect(store.settings.numberStyle == .compact)
        #expect(store.undoStack.isEmpty)
    }

    @Test func replacingKeepsABackup() throws {
        let store = store()
        store.update { $0.numberStyle = .precise }
        store.replace(with: AppSettings())

        let backup = try #require(store.backups.list().first)
        #expect(store.backups.load(backup)?.numberStyle == .precise)
    }

    @Test func keepsOnlyTheLastTenBackups() {
        let backups = SettingsBackups(
            directory: FileManager.default.temporaryDirectory
                .appending(path: "GlassWorkBackups-\(UUID().uuidString)")
        )
        for index in 0 ..< 13 {
            backups.create(from: AppSettings(), at: Date(timeIntervalSince1970: Double(index) * 60))
        }
        #expect(backups.list().count == SettingsBackups.limit)
    }

    @Test func aDamagedFileCanGoBackToTheLastSettingsThatWorked() async throws {
        let file = SettingsFile(
            url: FileManager.default.temporaryDirectory
                .appending(path: "GlassWorkDamaged-\(UUID().uuidString)/settings.json")
        )
        let first = SettingsStore(file: file)
        first.update { $0.numberStyle = .precise }
        await first.flush()
        try Data("{ broken".utf8).write(to: file.url)

        let store = SettingsStore(file: file)

        #expect(store.isFileUnreadable)
        #expect(store.backups.newestWorking()?.numberStyle == .precise)
        // The copy is not one of the dated backups.
        #expect(store.backups.list().isEmpty)
    }

    @Test func withoutALastWorkingCopyTheNewestReadableBackupIsUsed() throws {
        let backups = SettingsBackups(
            directory: FileManager.default.temporaryDirectory
                .appending(path: "GlassWorkNewest-\(UUID().uuidString)")
        )
        #expect(backups.newestWorking() == nil)
        var settings = AppSettings()
        settings.numberStyle = .precise
        backups.create(from: settings, at: Date(timeIntervalSince1970: 0))
        let damaged = backups.directory.appending(path: "settings-later.json")
        try Data("{ broken".utf8).write(to: damaged)

        #expect(backups.newestWorking()?.numberStyle == .precise)
    }
}
