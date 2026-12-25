import Foundation
@testable import GlassWorkCore

@MainActor
enum HardwareDisplaySamples {
    static let now = Date(timeIntervalSince1970: 1_800_000_000)
    static let options: [String: [String: String]] = [
        ModuleID.overview.rawValue: [
            ItemOption.showsCPU: "false",
            ItemOption.showsGPU: "false",
            ItemOption.showsDisk: "true",
        ],
        ModuleID.cpu.rawValue: [
            ItemOption.topAppsRanking: "memory", ItemOption.topAppsCount: "3", ItemOption.topAppsAverage: "oneMinute",
            ItemOption.excludedTopApps: "Editor", ItemOption.pinnedTopApps: "Music", ItemOption.normalizesCPU: "true",
            ItemOption.appsSort: "cpu", ItemOption.graphMinutes: "5",
        ],
        ModuleID.memory.rawValue: [
            ItemOption.showsSwap: "false",
            ItemOption.memoryFigure: "gigabytes",
            ItemOption.showsHistory: "false",
        ],
        ModuleID.disk.rawValue: [ItemOption.volumePath: "external", ItemOption.graphMinutes: "5"],
        ModuleID.network.rawValue: [
            ItemOption.networkInterface: "en5",
            ItemOption.rateUnit: "bits",
            ItemOption.graphMinutes: "5",
        ],
        ModuleID.gpu.rawValue: [ItemOption.showsHistory: "false", ItemOption.graphMinutes: "15"],
        ModuleID.sensors.rawValue: [
            "sensor": "sensor:missing",
            ItemOption.temperatureUnit: "fahrenheit",
            ItemOption.graphMinutes: "5",
        ],
        ModuleID.fans.rawValue: [ItemOption.showsHistory: "false", ItemOption.graphMinutes: "5"],
        ModuleID.battery.rawValue: [
            ItemOption.showsBatteryState: "false",
            ItemOption.showsBatteryHealth: "false",
            ItemOption.showsBatteryTime: "true",
        ],
        ModuleID.deviceBatteries.rawValue: [
            ItemOption.showsDeviceComponents: "true", ItemOption.hidesDisconnectedDevices: "false",
            ItemOption.excludedDevices: "mouse", ItemOption.deviceOrder: "keyboard\nheadphones",
            ItemOption.deviceWarningPrefix + "headphones": "40",
        ],
    ]

    static var snapshot: WidgetSnapshot {
        var snapshot = DataSamples.fanSnapshot
        snapshot.date = now
        snapshot.hardwareOptions = options
        snapshot.temperatureUnit = .fahrenheit
        snapshot.temperatureSource = "avgCPU"
        snapshot.cpuInfo = CPUInfo(brand: "Mac", performanceCores: 4, efficiencyCores: 4)
        snapshot.cpu = CPUSample(total: 0.3, user: 0.2, system: 0.1, idle: 0.7, cores: [])
        snapshot.memory = VMCounters(
            pageSize: 16384, free: 100_000, wired: 200_000, compressor: 100_000,
            purgeable: 1000, external: 200_000, internal: 900_000
        ).sample(total: 36_000_000_000, swapUsed: 1_200_000_000, swapTotal: 2_000_000_000, pressure: .normal)
        snapshot.battery = BatterySample(
            charge: 0.62, isCharging: false, isOnAC: false, minutesRemaining: 150,
            health: 0.93, cycleCount: 123, temperature: 30, adapterWatts: nil
        )
        snapshot.volumes = [
            DiskVolume(
                hardwareID: "startup",
                name: "Mac",
                path: "/",
                total: 1_000_000_000_000,
                free: 400_000_000_000,
                isInternal: true,
                isEjectable: false
            ),
            DiskVolume(
                hardwareID: "external",
                name: "Work",
                path: "/Volumes/Work",
                total: 2_000_000_000_000,
                free: 800_000_000_000,
                isInternal: false,
                isEjectable: true
            ),
        ]
        snapshot.sensors = SensorSample(readings: [
            SensorReading(key: "Tp01", group: .cpuPerformance, celsius: 40),
            SensorReading(key: "Tg01", group: .gpu, celsius: 60),
        ], fans: DataSamples.fans)
        let history = (0 ... 30).map { History<Double>.Point(
            date: now.addingTimeInterval(Double($0 - 30) * 10),
            value: 40 + Double($0 % 9)
        ) }
        snapshot.temperatureHistory = history
        snapshot.diskActivity = DiskActivity(read: 2_000_000, write: 1_000_000)
        snapshot.diskMinute = WidgetDiskHistory(read: history, write: history)
        snapshot.diskLonger = snapshot.diskMinute
        snapshot.network = NetworkSample(download: 3_000_000, upload: 600_000, interfaces: [
            .init(name: "en0", download: 1_000_000, upload: 100_000), .init(
                name: "en5",
                download: 2_000_000,
                upload: 500_000
            ),
        ], sessionReceived: 0, sessionSent: 0)
        snapshot.networkDetails = WidgetNetwork()
        snapshot.networkDetails?.usesBits = true
        snapshot.apps = [
            ProcessUsage(pid: 1, name: "Editor", cpu: 150, memory: 4_000_000_000),
            ProcessUsage(pid: 2, name: "Browser", cpu: 20, memory: 3_000_000_000),
            ProcessUsage(pid: 3, name: "Music", cpu: 1, memory: 400_000_000),
        ]
        snapshot.memoryApps = snapshot.apps
        snapshot.topAppsOptions = TopAppsOptions(options: options[ModuleID.cpu.rawValue] ?? [:])
        var mouse = DeviceBattery(name: "Mouse", kind: .mouse, charge: 0.1)
        mouse.hardwareID = "mouse"
        var keyboard = DeviceBattery(name: "Keyboard", kind: .keyboard, charge: 0.8)
        keyboard.hardwareID = "keyboard"
        var headphones = DeviceBattery(name: "Headphones", kind: .headphones, charge: 0.3)
        headphones.hardwareID = "headphones"
        headphones.leftCharge = 0.3
        headphones.rightCharge = 0.6
        headphones.caseCharge = 0.8
        headphones.isConnected = false
        var hardware = HardwareInstanceData()
        hardware.sensors = snapshot.sensors
        hardware.network = snapshot.network
        hardware.temperatureHistories = ["sensor:Tg01": history]
        hardware.interfaceHistories = ["en5": WidgetRateHistory(download: history, upload: history)]
        hardware.devices = [mouse, keyboard, headphones]
        snapshot.instanceData = WidgetInstanceData()
        snapshot.instanceData?.hardware = hardware
        snapshot.devices = snapshot.displayOptions(.deviceBatteries).devices(hardware.devices ?? [])
        return snapshot
    }
}
