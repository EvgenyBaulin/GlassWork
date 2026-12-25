import Foundation
@testable import GlassWorkCore
import Testing

struct HardwareWidgetSelectionTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private var snapshot: WidgetSnapshot {
        var result = WidgetSnapshot(date: now)
        result.sensors = SensorSample(readings: [
            SensorReading(key: "Tp01", group: .cpuPerformance, celsius: 40),
            SensorReading(key: "Tg01", group: .gpu, celsius: 60),
        ], fans: [])
        result.temperatureSource = "avgCPU"
        result.volumes = [
            DiskVolume(
                hardwareID: "startup",
                name: "Mac",
                path: "/",
                total: 1000,
                free: 500,
                isInternal: true,
                isEjectable: false
            ),
            DiskVolume(
                hardwareID: "external",
                name: "Work",
                path: "/Volumes/Work",
                total: 1000,
                free: 800,
                isInternal: false,
                isEjectable: true
            ),
        ]
        let network = NetworkSample(download: 30, upload: 3, interfaces: [
            .init(name: "en0", download: 10, upload: 1), .init(name: "en5", download: 20, upload: 2),
        ], sessionReceived: 1000, sessionSent: 500)
        result.network = network
        result.networkDetails = WidgetNetwork()
        result.networkDetails?.usesBits = true
        result.devices = [DeviceBattery(name: "Mouse", kind: .mouse, charge: 0.1)]
        var hardware = HardwareInstanceData()
        hardware.sensors = result.sensors
        hardware.network = network
        hardware.temperatureHistories = ["sensor:Tg01": [History.Point(date: now, value: 60)]]
        hardware.interfaceHistories = ["en5": WidgetRateHistory(download: [History.Point(date: now, value: 20)])]
        hardware.devices = (result.devices ?? []) + [DeviceBattery(name: "Keyboard", kind: .keyboard, charge: 0.8)]
        result.instanceData = WidgetInstanceData()
        result.instanceData?.hardware = hardware
        return result
    }

    @Test func independentlySelectedSensorsAndMissingSensorFallback() {
        let source = snapshot
        var first = WidgetInstanceSelection()
        first.hardware.sensorID = "sensor:Tg01"
        let selected = first.project(source, at: now, kind: .temperature)
        #expect(selected.temperatureSource == "sensor:Tg01")
        #expect(selected.sensors?.celsius(for: .sensor("Tg01")) == 60)
        #expect(selected.temperatureHistory?.first?.value == 60)
        var second = WidgetInstanceSelection()
        second.hardware.sensorID = "sensor:gone"
        #expect(second.project(source, at: now, kind: .temperature).temperatureSource == "avgCPU")
        #expect(source.temperatureSource == "avgCPU")
    }

    @Test func stableVolumeSelectionSurvivesRenamingAndMissingVolumeFallsBack() {
        var source = snapshot
        source.volumes[1].path = "/Volumes/Renamed"
        var selection = WidgetInstanceSelection()
        selection.hardware.volumeID = "external"
        #expect(selection.project(source, at: now, kind: .storage).volumes.first?.path == "/Volumes/Renamed")
        selection.hardware.volumeID = "/Volumes/Renamed"
        #expect(selection.project(source, at: now, kind: .storage).volumes.first?.hardwareID == "external")
        selection.hardware.volumeID = "gone"
        #expect(selection.project(source, at: now, kind: .storage).volumes == source.volumes)
    }

    @Test func independentInterfacesDoNotBorrowAggregateTotalsOrHistory() {
        let source = snapshot
        var selection = WidgetInstanceSelection()
        selection.hardware.interfaceID = "en5"
        let selected = selection.project(source, at: now, kind: .network)
        #expect(selected.network?.download == 20 && selected.network?.upload == 2)
        #expect(selected.networkDetails?.minute.download.first?.value == 20)
        #expect(selected.networkDetails?.today.received == 0)
        #expect(selected.networkDetails?.usesBits == true && selected.networkUsesSelectedInterface == true)
        selection.hardware.interfaceID = "gone"
        #expect(selection.project(source, at: now, kind: .network).network == source.network)
        #expect(source.network?.download == 30)
    }

    @Test func accessoryOrderOverridesGlobalExclusionsAndMissingChoiceFallsBackAsAWhole() {
        var source = snapshot
        source.hardwareOptions = [ModuleID.deviceBatteries.rawValue: [ItemOption.excludedDevices: "Keyboard"]]
        var selection = WidgetInstanceSelection()
        selection.hardware.deviceIDs = ["Keyboard", "Mouse"]
        let selected = selection.project(source, at: now, kind: .devices)
        #expect(selected.displayOptions(.deviceBatteries).devices(selected.devices ?? []).map(\.id) == [
            "Keyboard",
            "Mouse",
        ])
        selection.hardware.deviceIDs = ["Keyboard", "gone"]
        #expect(selection.project(source, at: now, kind: .devices).devices == source.devices)
        #expect(source.devices?.count == 1)
    }

    @Test func independentProcessRankingAndCounts() {
        var source = snapshot
        source.topAppsOptions = TopAppsOptions(ranking: .cpu, count: 8)
        source.apps = [ProcessUsage(pid: 1, name: "CPU", cpu: 100, memory: 10)]
        source.memoryApps = [ProcessUsage(pid: 2, name: "Memory", cpu: 1, memory: 100)]
        var selection = WidgetInstanceSelection()
        selection.hardware.ranking = .memory
        selection.hardware.count = 3
        let selected = selection.project(source, at: now, kind: .topApps)
        #expect(selected.topAppsOptions?.ranked(selected, limit: 1).first?.pid == 2)
        #expect(selected.topAppsOptions?.count == 3 && selected.topAppsHasRankingOverride == true)
        #expect(source.topAppsOptions?.ranking == .cpu && source.topAppsOptions?.count == 8)
    }

    @Test func longerInstancePeriodDoesNotReuseGloballyTrimmedHistory() {
        var source = snapshot
        let points = [0, 120, 600].map { History<Double>.Point(date: now.addingTimeInterval(-Double($0)), value: 10) }
        source.instanceData?.hardware?.networkHistory = WidgetRateHistory(download: points)
        source.networkDetails?.longer = WidgetRateHistory(download: points)
        source.hardwareOptions = [ModuleID.network.rawValue: [ItemOption.graphMinutes: "1"]]
        let narrow = source.applyingHardwareHistory(at: now)
        #expect(narrow.networkDetails?.longer.download.count == 1)
        var selection = WidgetInstanceSelection()
        selection.hardware.graphMinutes = 15
        #expect(selection.project(narrow, at: now, kind: .network).networkDetails?.longer.download.count == 3)
    }

    @Test func hardwareQueriesReadOnlyPublishedCatalogsAndKeepMissingIdentifiers() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = SnapshotStore(directory: directory)
        try store.write(snapshot, for: WidgetSnapshot.key)
        let sensors = try await WidgetSensorQuery(store: store).suggestedEntities()
        #expect(sensors.contains { $0.id == "sensor:Tg01" })
        let volumes = try await WidgetVolumeQuery(store: store).suggestedEntities()
        #expect(volumes.map(\.id) == ["startup", "external"])
        let interfaces = try await WidgetInterfaceQuery(store: store).suggestedEntities()
        #expect(interfaces.map(\.id) == ["en0", "en5"])
        let devices = try await WidgetAccessoryQuery(store: store).entities(for: ["Keyboard", "gone"])
        #expect(devices.map(\.id) == ["Keyboard", "gone"])
        #expect(!devices[0].isUnavailable && devices[1].isUnavailable)
    }

    @Test func oldSnapshotDoesNotRequireHardwareCatalogOrOptions() throws {
        let encoded = try JSONEncoder().encode(snapshot)
        var object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        for key in [
            "instanceData",
            "hardwareOptions",
            "temperatureSource",
            "networkUsesSelectedInterface",
            "topAppsHasRankingOverride",
        ] {
            object.removeValue(forKey: key)
        }
        let data = try JSONSerialization.data(withJSONObject: object)
        let loaded = try JSONDecoder().decode(WidgetSnapshot.self, from: data)
        #expect(loaded.instanceData == nil && loaded.hardwareOptions == nil)
        var selection = WidgetInstanceSelection()
        selection.hardware.sensorID = "sensor:Tg01"
        #expect(selection.project(loaded, at: now, kind: .temperature).sensors == loaded.sensors)
    }
}
