import Foundation

/// Display choices shared by panels, cards and snapshots. Collection and control policies live separately.
public struct HardwareDisplayOptions: Sendable, Equatable {
    public static let modules: Set<ModuleID> = [
        .overview, .cpu, .memory, .disk, .network, .gpu, .sensors, .fans, .battery, .deviceBatteries,
    ]
    public let values: [String: String]

    public init(options: [String: String] = [:]) { values = options }

    public var showsHistory: Bool { values.flag(ItemOption.showsHistory, default: true) }
    public var showsState: Bool { values.flag(ItemOption.showsBatteryState, default: true) }
    public var showsTime: Bool { values.flag(ItemOption.showsBatteryTime, default: true) }
    public var showsHealth: Bool { values.flag(ItemOption.showsBatteryHealth, default: true) }
    public var showsComponents: Bool { values.flag(ItemOption.showsDeviceComponents, default: false) }
    public var hidesDisconnected: Bool { values.flag(ItemOption.hidesDisconnectedDevices, default: true) }
    public var sensor: SensorChoice { values["sensor"].flatMap(SensorChoice.init(rawValue:)) ?? .averageCPU }
    public var period: TimeInterval? { values[ItemOption.graphMinutes] == nil ? nil : values.graphSpan }

    public static let displayKeys: Set<String> = [
        ItemOption.showsGPU, ItemOption.showsHistory, ItemOption.showsBatteryState, ItemOption.showsBatteryTime,
        ItemOption.showsBatteryHealth, ItemOption.showsDeviceComponents, ItemOption.hidesDisconnectedDevices,
        ItemOption.deviceOrder, ItemOption.excludedDevices, ItemOption.excludedTopApps, ItemOption.pinnedTopApps,
        ItemOption.topAppsProcesses, ItemOption.normalizesCPU, ItemOption.appsSort, ItemOption.graphMinutes,
        ItemOption.topAppsRanking, ItemOption.topAppsCount, ItemOption.topAppsAverage,
        ItemOption.appsHistoryMinutes, ItemOption.appsShowsCPU, ItemOption.appsShowsMemory, ItemOption.appsShowsHistory,
    ]

    public static func resetting(_ values: [String: String], additionalKeys: Set<String> = []) -> [String: String] {
        let keys = displayKeys.union(additionalKeys)
        return values.filter { !keys.contains($0.key) && !$0.key.hasPrefix(ItemOption.deviceWarningPrefix) }
    }

    public func history(_ points: [History<Double>.Point]?, at date: Date) -> [History<Double>.Point]? {
        guard showsHistory else { return [] }
        guard let period else { return points }
        return points?.filter { $0.date >= date.addingTimeInterval(-period) && $0.date <= date }
    }

    public func devices(_ devices: [DeviceBattery]) -> [DeviceBattery] {
        let selection = DeviceSelection(options: values)
        let filtered = selection.filter(devices).filter { !hidesDisconnected || $0.isConnected != false }
        let order = (values[ItemOption.deviceOrder] ?? "").split(separator: "\n").map(String.init)
        return filtered.sorted { left, right in
            let leftIndex = order.firstIndex(of: left.id) ?? order.firstIndex(of: left.name) ?? order.count
            let rightIndex = order.firstIndex(of: right.id) ?? order.firstIndex(of: right.name) ?? order.count
            return leftIndex == rightIndex ? (left.charge, left.id) < (right.charge, right.id) : leftIndex < rightIndex
        }
    }

    public func warning(for device: DeviceBattery) -> Double {
        let fallback = values.number(ItemOption.warnBelow, default: 20)
        return Double(min(100, max(0, values.number(ItemOption.deviceWarningPrefix + device.id, default: fallback)))) /
            100
    }
}

public extension WidgetSnapshot {
    func displayOptions(_ module: ModuleID) -> HardwareDisplayOptions {
        HardwareDisplayOptions(options: hardwareOptions?[module.rawValue] ?? [:])
    }
}
