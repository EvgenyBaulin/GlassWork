import Foundation

extension SystemMonitor {
    private static let hardwareWidgetKinds: Set<WidgetKind> = [
        .activity, .battery, .macHealth, .storage, .temperature, .topApps, .network, .devices, .diskActivity, .fans,
    ]

    func recordHardwareSources(sensors: SensorSample?, network: NetworkSample?, at date: Date) {
        if let sensors, demand.widgetTemperatures {
            let choices: [SensorChoice] = [.averageCPU, .hottestCPU, .averageGPU, .averageSoC]
                + sensors.cappedForWidgets().readings.map { .sensor($0.key) }
                + [HardwareDisplayOptions(options: hardwareOptions[ModuleID.sensors.rawValue] ?? [:]).sensor]
            let keys = Set(choices.map(\.rawValue))
            widgetTemperatureTracks = widgetTemperatureTracks.filter { keys.contains($0.key) }
            for choice in Set(choices) {
                if let value = sensors.celsius(for: choice) {
                    widgetTemperatureTracks[choice.rawValue, default: TieredHistory()].append(value, at: date)
                }
            }
        }
        if let network {
            allNetwork = network
            guard demand.networkApps else { widgetInterfaceTracks = [:]; return }
            let keys = Set(network.interfaces.map(\.name))
            widgetInterfaceTracks = widgetInterfaceTracks.filter { keys.contains($0.key) }
            for interface in network.interfaces {
                var tracks = widgetInterfaceTracks[interface.name] ?? (TieredHistory(), TieredHistory())
                tracks.0.append(interface.download, at: date)
                tracks.1.append(interface.upload, at: date)
                widgetInterfaceTracks[interface.name] = tracks
            }
        }
    }

    func addHardwareDisplay(to snapshot: inout WidgetSnapshot, for kinds: Set<WidgetKind>, at date: Date) {
        guard !kinds.isDisjoint(with: Self.hardwareWidgetKinds) else { return }
        snapshot.hardwareOptions = hardwareOptions
        var data = snapshot.instanceData ?? WidgetInstanceData()
        var hardware = HardwareInstanceData()
        if kinds.contains(.temperature) { addTemperature(to: &snapshot, hardware: &hardware, at: date) }
        if kinds.contains(.network) {
            hardware.network = allNetwork
            hardware.interfaceHistories = widgetInterfaceTracks.mapValues {
                WidgetRateHistory(
                    download: $0.0.points(in: .hour, now: date).filter { $0.date >= date.addingTimeInterval(-900) },
                    upload: $0.1.points(in: .hour, now: date).filter { $0.date >= date.addingTimeInterval(-900) }
                )
            }
        }
        if !kinds.isDisjoint(with: [.devices, .battery]) {
            hardware.devices = hasReadDevices ? knownDeviceBatteries : nil
            let options = HardwareDisplayOptions(options: hardwareOptions[ModuleID.deviceBatteries.rawValue] ?? [:])
            snapshot.devices = hardware.devices.map(options.devices)
        }
        if kinds.contains(.network) {
            hardware.networkHistory = WidgetRateHistory(
                download: histories[.download]?.points(in: .hour, now: date)
                    .filter { $0.date >= date.addingTimeInterval(-900) } ?? [],
                upload: histories[.upload]?.points(in: .hour, now: date)
                    .filter { $0.date >= date.addingTimeInterval(-900) } ?? []
            )
            snapshot.networkDetails?.longer = hardware.networkHistory ?? WidgetRateHistory()
        }
        if !kinds.isDisjoint(with: [.diskActivity, .storage]) {
            hardware.diskHistory = diskHistory(.hour, seconds: 900, at: date)
            if HardwareDisplayOptions(options: hardwareOptions[ModuleID.disk.rawValue] ?? [:]).period != nil {
                snapshot.diskLonger = hardware.diskHistory
            }
        }
        if !kinds.isDisjoint(with: [.topApps, .activity]) {
            addTopApps(options: TopAppsOptions(options: hardwareOptions[ModuleID.cpu.rawValue] ?? [:]), to: &snapshot)
        }
        data.hardware = hardware
        snapshot.instanceData = data
    }

    private func addTemperature(
        to snapshot: inout WidgetSnapshot,
        hardware: inout HardwareInstanceData,
        at date: Date
    ) {
        let requested = HardwareDisplayOptions(options: hardwareOptions[ModuleID.sensors.rawValue] ?? [:]).sensor
        let key: String? = if case let .sensor(key) = requested { key } else { nil }
        hardware.sensors = sensors?.cappedForWidgets(preferredKey: key)
        snapshot.sensors = hardware.sensors
        hardware.temperatureHistories = widgetTemperatureTracks.mapValues {
            $0.points(in: .hour, now: date).filter { $0.date >= date.addingTimeInterval(-900) }
        }
        let options = HardwareDisplayOptions(options: hardwareOptions[ModuleID.sensors.rawValue] ?? [:])
        let choice = sensors?.celsius(for: options.sensor) == nil ? SensorChoice.averageCPU : options.sensor
        snapshot.temperatureSource = choice.rawValue
        snapshot.temperatureHistory = choice == temperatureSource
            ? histories[.temperature]?.points(in: .hour, now: date)
            : hardware.temperatureHistories?[choice.rawValue]
    }
}

public extension [DiskVolume] {
    func startingWithVolume(_ id: String?) -> [DiskVolume] {
        guard let id, let selected = first(where: { $0.selectionID == id || $0.path == id }) else { return self }
        return [selected] + filter { $0.id != selected.id }
    }
}

public extension SystemMonitor {
    func displayPoints(
        _ metric: Metric,
        module: ModuleID,
        in range: TieredHistory.Range,
        at date: Date = Date()
    ) -> [History<Double>.Point] {
        let options = HardwareDisplayOptions(options: hardwareOptions[module.rawValue] ?? [:])
        return options.history(points(metric, in: options.period == nil ? range : .hour), at: date) ?? []
    }

    var displayedDevices: [DeviceBattery] {
        let options = HardwareDisplayOptions(options: hardwareOptions[ModuleID.deviceBatteries.rawValue] ?? [:])
        return options.devices(knownDeviceBatteries.isEmpty ? deviceBatteries : knownDeviceBatteries)
    }
}
