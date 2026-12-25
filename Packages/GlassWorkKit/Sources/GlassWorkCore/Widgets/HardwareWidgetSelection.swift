import Foundation

/// Bounded hardware catalogs collected by the app. Extensions never query hardware themselves.
public struct HardwareInstanceData: Codable, Sendable, Equatable {
    public var sensors: SensorSample?
    public var temperatureHistories: [String: [History<Double>.Point]]?
    public var network: NetworkSample?
    public var interfaceHistories: [String: WidgetRateHistory]?
    public var networkHistory: WidgetRateHistory?
    public var diskHistory: WidgetDiskHistory?
    public var devices: [DeviceBattery]?
    public init() {}
}

/// Empty identifiers inherit the app. Missing hardware falls back to the app's complete choice.
public struct HardwareWidgetSelection: Sendable, Equatable {
    public var sensorID: String?
    public var volumeID: String?
    public var interfaceID: String?
    public var deviceIDs: [String] = []
    public var graphMinutes: Int?
    public var ranking: TopAppsRanking?
    public var count: Int?
    public init() {}

    public func project(_ source: WidgetSnapshot, at date: Date, kind: WidgetKind?) -> WidgetSnapshot {
        var result = source
        if let sensorID, let choice = SensorChoice(rawValue: sensorID),
           let sample = source.instanceData?.hardware?.sensors, sample.celsius(for: choice) != nil
        {
            result.temperatureSource = sensorID
            result.sensors = sample
            result.temperatureHistory = source.instanceData?.hardware?.temperatureHistories?[sensorID]
        }
        if let volumeID,
           let volume = source.volumes.first(where: { $0.selectionID == volumeID || $0.path == volumeID })
        {
            result.volumes = [volume] + source.volumes.filter { $0.id != volume.id }
        }
        if let interfaceID, let network = source.instanceData?.hardware?.network,
           network.interfaces.contains(where: { $0.name == interfaceID })
        {
            result.network = network.only(interfaceID)
            result.network?.sessionReceived = 0
            result.network?.sessionSent = 0
            var details = WidgetNetwork(interface: interfaceID)
            // Totals, routes and app traffic cannot be attributed to an arbitrary interface.
            let history = source.instanceData?.hardware?.interfaceHistories?[interfaceID] ?? WidgetRateHistory()
            details.minute = history
            details.longer = history
            details.usesBits = source.networkDetails?.usesBits
            result.networkDetails = details
            result.networkUsesSelectedInterface = true
        }
        selectDevices(from: source, into: &result, kind: kind)
        if let graphMinutes, [1, 5, 15].contains(graphMinutes) {
            if kind == .network, interfaceID == nil, let history = source.instanceData?.hardware?.networkHistory {
                result.networkDetails?.minute = history
                result.networkDetails?.longer = history
            }
            let module = kind == .network ? ModuleID.network : kind == .diskActivity ? .disk : .sensors
            result.hardwareOptions = result.hardwareOptions ?? [:]
            result.hardwareOptions?[module.rawValue, default: [:]][ItemOption.graphMinutes] = String(graphMinutes)
        }
        if ranking != nil || count != nil {
            var options = source.topAppsOptions ?? TopAppsOptions()
            if let ranking { options.ranking = ranking; result.topAppsHasRankingOverride = true }
            if let count, TopAppsOptions.counts.contains(count) { options.count = count }
            result.topAppsOptions = options
        }
        return result.applyingHardwareHistory(at: date)
    }

    private func selectDevices(from source: WidgetSnapshot, into result: inout WidgetSnapshot, kind: WidgetKind?) {
        if !deviceIDs.isEmpty, let available = source.instanceData?.hardware?.devices,
           Set(deviceIDs)
               .isSubset(of: Set(
                   available
                       .filter { !source.displayOptions(.deviceBatteries).hidesDisconnected || $0.isConnected != false }
                       .map(\.id)
               ))
        {
            if kind == .battery { result.battery = nil; result.batteryUsesAccessories = true }
            result.devices = deviceIDs.compactMap { id in available.first { $0.id == id } }
            var options = result.hardwareOptions?[ModuleID.deviceBatteries.rawValue] ?? [:]
            options[ItemOption.excludedDevices] = ""
            options[ItemOption.deviceOrder] = deviceIDs.joined(separator: "\n")
            result.hardwareOptions = result.hardwareOptions ?? [:]
            result.hardwareOptions?[ModuleID.deviceBatteries.rawValue] = options
        }
    }
}

public extension WidgetSnapshot {
    func applyingHardwareHistory(at date: Date) -> WidgetSnapshot {
        var result = self
        let temperature = displayOptions(.sensors)
        result.temperatureHistory = temperature.history(temperatureHistory, at: date)
        let memory = displayOptions(.memory)
        result.memoryHistory = memory.history(memoryHistory, at: date)
        result.memoryPressureHistory = memory.history(memoryPressureHistory, at: date)
        let network = displayOptions(.network)
        func rates(_ points: WidgetRateHistory) -> WidgetRateHistory {
            WidgetRateHistory(
                download: network.history(points.download, at: date) ?? [],
                upload: network.history(points.upload, at: date) ?? []
            )
        }
        if let period = network.period, period > 60, let longer = networkDetails?.longer {
            result.networkDetails?.minute = rates(longer)
        } else if let minute = networkDetails?.minute { result.networkDetails?.minute = rates(minute) }
        if let longer = networkDetails?.longer { result.networkDetails?.longer = WidgetRateHistory(
            download: network.history(longer.download, at: date)?
                .filter { $0.date >= date.addingTimeInterval(-(network.period ?? 300)) } ?? [],
            upload: network.history(longer.upload, at: date)?
                .filter { $0.date >= date.addingTimeInterval(-(network.period ?? 300)) } ?? []
        ) }
        let disk = displayOptions(.disk)
        func diskPoints(_ points: WidgetDiskHistory?) -> WidgetDiskHistory? {
            points.map { WidgetDiskHistory(
                read: disk.history($0.read, at: date) ?? [],
                write: disk.history($0.write, at: date) ?? []
            ) }
        }
        result.diskMinute = diskPoints((disk.period ?? 60) > 60 ? diskLonger : diskMinute)
        result.diskLonger = diskPoints(diskLonger)
        let fans = displayOptions(.fans)
        result.fanHistory = fanHistory?.mapValues { fans.history($0, at: date) ?? [] }
        return result
    }
}
