import Foundation
@testable import GlassWorkCore
import Testing

struct HardwareDisplayTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func defaultsAndOldJSON() throws {
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
        for module in HardwareDisplayOptions.modules {
            let options = HardwareDisplayOptions(options: settings.module(module)?.options ?? [:])
            #expect(options.showsHistory && options.showsState && options.showsTime && options.showsHealth)
            #expect(!options.showsComponents && options.hidesDisconnected)
            #expect(options.period == nil && options.sensor == .averageCPU)
        }
        let old = Data("""
        {"modules":[{"id":"network","mode":"menuBar","style":"figure",
        "options":{"interface":"en5","units":"bits"}}]}
        """.utf8)
        let loaded = try JSONDecoder().decode(AppSettings.self, from: old)
        #expect(loaded.module(.network)?.options[ItemOption.networkInterface] == "en5")
        let top = try JSONDecoder().decode(TopAppsOptions.self, from: Data("{}".utf8))
        #expect(top == TopAppsOptions())
        let oldDevice = try JSONDecoder().decode(DeviceBattery.self, from: Data("""
        {"name":"Keyboard","kind":"keyboard","charge":0.6}
        """.utf8))
        #expect(oldDevice.id == "Keyboard" && oldDevice.hardwareID == nil && oldDevice.isConnected == nil)
        #expect(oldDevice.leftCharge == nil && !oldDevice.isCharging)
        let future = try JSONDecoder().decode(TopAppsOptions.self, from: Data("""
        {"ranking":"future","averageOver":"future","count":999}
        """.utf8))
        #expect(future == TopAppsOptions())
    }

    @Test func eachHistoryPeriodAndVisibility() {
        let points = [0, 60, 300, 900, 901].map { seconds in
            History<Double>.Point(date: now.addingTimeInterval(-Double(seconds)), value: Double(seconds))
        }
        #expect(HardwareDisplayOptions().history(points, at: now) == points)
        for (minutes, count) in [(1, 2), (5, 3), (15, 4)] {
            let options = HardwareDisplayOptions(options: [ItemOption.graphMinutes: String(minutes)])
            #expect(options.history(points, at: now)?.count == count)
        }
        #expect(HardwareDisplayOptions(options: [ItemOption.showsHistory: "false"]).history(points, at: now) == [])
        #expect(HardwareDisplayOptions(options: [ItemOption.graphMinutes: "999"]).period == 60)
    }

    @Test func accessorySelectionOrderWarningsAndDisconnectedReadings() {
        var mouse = DeviceBattery(name: "Mouse", kind: .mouse, charge: 0.1)
        mouse.hardwareID = "mouse-id"
        var keyboard = DeviceBattery(name: "Keyboard", kind: .keyboard, charge: 0.8)
        keyboard.hardwareID = "keyboard-id"
        var away = DeviceBattery(name: "Away", kind: .headphones, charge: 0.2)
        away.isConnected = false
        let devices = [keyboard, away, mouse]
        #expect(HardwareDisplayOptions().devices(devices).map(\.id) == ["mouse-id", "keyboard-id"])
        let selected = HardwareDisplayOptions(options: [ItemOption.excludedDevices: "mouse-id"])
        #expect(selected.devices(devices).map(\.id) == ["keyboard-id"])
        let legacy = HardwareDisplayOptions(options: [ItemOption.excludedDevices: "Mouse"])
        #expect(legacy.devices(devices) == selected.devices(devices))
        let ordered = HardwareDisplayOptions(options: [
            ItemOption.deviceOrder: "keyboard-id\nmouse-id", ItemOption.hidesDisconnectedDevices: "false",
            ItemOption.deviceWarningPrefix + mouse.id: "35",
        ])
        #expect(ordered.devices(devices).map(\.id) == ["keyboard-id", "mouse-id", "Away"])
        #expect(ordered.warning(for: mouse) == 0.35)
        #expect(ordered.warning(for: keyboard) == 0.2)
    }

    @Test func stableAccessoryIdentityAndComponents() throws {
        let json = Data("""
        {"SPBluetoothDataType":[{"device_connected":[{"Headphones":{
        "device_address":"AA-BB-CC","device_batteryLevelLeft":"60%",
        "device_batteryLevelRight":"40%","device_batteryLevelCase":"80%"}}]}]}
        """.utf8)
        let device = try #require(DeviceBatteryReader.parseBluetooth(json).first)
        #expect(device.id == "aa-bb-cc" && device.charge == 0.6)
        #expect(device.leftCharge == 0.6 && device.rightCharge == 0.4 && device.caseCharge == 0.8)
        let restored = try JSONDecoder().decode(DeviceBattery.self, from: JSONEncoder().encode(device))
        #expect(restored == device)
    }

    @Test func selectedSensorSurvivesWidgetPayloadCap() {
        let readings = (0 ..< 130).map { SensorReading(key: "other\($0)", group: .other, celsius: 40) }
        let sample = SensorSample(readings: readings, fans: [])
        let capped = sample.cappedForWidgets(limit: 3, preferredKey: "other129")
        #expect(capped.readings.count == 3 && capped.readings.contains { $0.key == "other129" })
        #expect(sample.cappedForWidgets(limit: 0, preferredKey: "other129").readings.isEmpty)
    }

    @Test func processFiltersPinsSourcesAndUnits() {
        let rows = [
            ProcessUsage(bundleID: "app.editor", pid: 1, name: "Editor", cpu: 200, memory: 100),
            ProcessUsage(pid: 2, name: "Browser", cpu: 50, memory: 300),
            ProcessUsage(pid: 3, name: "Quiet", cpu: 1, memory: 200),
        ]
        var options = TopAppsOptions(options: [
            ItemOption.excludedTopApps: "app.editor", ItemOption.pinnedTopApps: "Quiet\nEditor",
            ItemOption.normalizesCPU: "true",
        ])
        let projected = options.project(rows, cores: 4, limit: 3)
        #expect(projected.map(\.name) == ["Quiet", "Browser"])
        #expect(projected.last?.cpu == 12.5)
        options.pinned = []
        options.ranking = .memory
        #expect(options.project(rows, limit: 1).first?.name == "Browser")
        var snapshot = WidgetSnapshot(date: now)
        snapshot.apps = [rows[1]]
        snapshot.processes = [rows[2]]
        options.usesProcesses = true
        #expect(options.ranked(snapshot, limit: 5).map(\.pid) == [3])
        options.usesProcesses = false
        #expect(options.ranked(snapshot, limit: 5).map(\.pid) == [2])
        #expect(Format.temperature(100, unit: .fahrenheit).hasPrefix("212"))
        #expect(Format.bitRate(1000, style: .precise) != Format.rate(1000, style: .precise))
    }

    @Test func appColumnsHistoryAndSort() {
        let defaults = AppDisplayOptions()
        #expect(defaults.sort == .memory && defaults.historyMinutes == 60)
        #expect(defaults.columns == [.cpu, .memory, .history])
        let points = [0, 600, 1800, 7200].map {
            AppUsagePoint(date: now.addingTimeInterval(-Double($0)), cpu: 20, memory: 100)
        }
        let selected = AppDisplayOptions(options: [
            ItemOption.appsSort: "cpu", ItemOption.appsHistoryMinutes: "15", ItemOption.appsShowsMemory: "false",
        ])
        #expect(selected.sort == .cpu && selected.columns == [.cpu, .history])
        #expect(selected.history(points, at: now).count == 2)
        #expect(AppDisplayOptions(options: [ItemOption.appsShowsHistory: "false"]).history(points, at: now).isEmpty)
        #expect(AppDisplayOptions(options: [ItemOption.appsHistoryMinutes: "0"]).historyMinutes == 60)
    }

    @Test func resetSaveReloadKeepsUnknownModuleAndOptionKeys() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = SettingsFile(url: directory.appending(path: "settings.json"))
        try Data("""
        {"futureRoot":true,"modules":[{"id":"cpu","mode":"menuBar","style":"figure",
        "futureModule":{"nested":42},"options":{"showHistory":"false","appsSort":"cpu",
        "excludedTopApps":"Editor","futureOption":"keep"}},{"id":"deviceBatteries","mode":"hubOnly",
        "style":"figure","futureModule":99,"options":{"deviceOrder":"mouse-id","excludedDevices":"Mouse",
        "deviceWarning:mouse-id":"30","seenDeviceIDs":"mouse-id","deviceName:mouse-id":"Mouse"}}]}
        """.utf8).write(to: file.url)
        var settings = try #require(try file.load())
        #expect(AppDisplayOptions(options: settings.module(.cpu)?.options ?? [:]).sort == .cpu)
        for module in [ModuleID.cpu, .deviceBatteries] {
            settings.update(module) { $0.options = HardwareDisplayOptions.resetting($0.options) }
        }
        _ = try file.save(settings)
        let loaded = try #require(try file.load())
        #expect(loaded.module(.cpu)?.options["futureOption"] == "keep")
        #expect(loaded.module(.cpu)?.options[ItemOption.appsSort] == nil)
        #expect(TopAppsOptions(options: loaded.module(.cpu)?.options ?? [:]) == TopAppsOptions())
        let display = HardwareDisplayOptions(options: loaded.module(.cpu)?.options ?? [:])
        #expect(display.showsHistory)
        #expect(loaded.module(.deviceBatteries)?.options[ItemOption.deviceOrder] == nil)
        #expect(loaded.module(.deviceBatteries)?.options[ItemOption.deviceWarningPrefix + "mouse-id"] == nil)
        #expect(loaded.module(.deviceBatteries)?.options[ItemOption.seenDeviceIDs] == "mouse-id")
        let object = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file.url)) as? [String: Any])
        let modules = try #require(object["modules"] as? [[String: Any]])
        let cpu = try #require(modules.first { $0["id"] as? String == "cpu" })
        #expect((cpu["futureModule"] as? [String: Int])?["nested"] == 42)
        #expect(object["futureRoot"] as? Bool == true)
    }
}
