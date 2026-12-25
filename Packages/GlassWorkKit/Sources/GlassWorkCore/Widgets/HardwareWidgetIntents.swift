import AppIntents
import Foundation

public enum WidgetHardwarePeriod: String, AppEnum {
    case app, minute, fiveMinutes, fifteenMinutes
    public static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Graph span")
    public static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .app: "Use app settings", .minute: "1 minute", .fiveMinutes: "5 minutes", .fifteenMinutes: "15 minutes",
    ]
    public var minutes: Int? {
        switch self {
        case .app: nil
        case .minute: 1
        case .fiveMinutes: 5
        case .fifteenMinutes: 15
        }
    }
}

public struct TemperatureWidgetIntent: SnapshotConfigurationIntent {
    public static let title: LocalizedStringResource = "Widget temperature"
    @Parameter(title: "Temperature source") public var sensor: WidgetSensorEntity?
    @Parameter(title: "Graph span", default: .app) public var period: WidgetHardwarePeriod
    public init() {}
    public var selection: WidgetInstanceSelection {
        var result = WidgetInstanceSelection()
        result.hardware.sensorID = sensor?.id
        result.hardware.graphMinutes = period.minutes
        return result
    }
}

public struct StorageWidgetIntent: SnapshotConfigurationIntent {
    public static let title: LocalizedStringResource = "Widget storage"
    @Parameter(title: "Volume") public var volume: WidgetVolumeEntity?
    public init() {}
    public var selection: WidgetInstanceSelection {
        var result = WidgetInstanceSelection()
        result.hardware.volumeID = volume?.id
        return result
    }
}

public struct NetworkWidgetIntent: SnapshotConfigurationIntent {
    public static let title: LocalizedStringResource = "Widget network"
    @Parameter(title: "Network interface") public var interface: WidgetInterfaceEntity?
    @Parameter(title: "Graph span", default: .app) public var period: WidgetHardwarePeriod
    public init() {}
    public var selection: WidgetInstanceSelection {
        var result = WidgetInstanceSelection()
        result.hardware.interfaceID = interface?.id
        result.hardware.graphMinutes = period.minutes
        return result
    }
}

public struct DevicesWidgetIntent: SnapshotConfigurationIntent {
    public static let title: LocalizedStringResource = "Widget accessories"
    public static let description =
        IntentDescription("Choose accessories in display order. Leave empty to use app settings.")
    @Parameter(title: "Accessories", size: IntentCollectionSize(
        min: 0,
        max: 16
    )) public var devices: [WidgetAccessoryEntity]?
    public init() {}
    public var selection: WidgetInstanceSelection {
        var result = WidgetInstanceSelection()
        result.hardware.deviceIDs = devices?.map(\.id) ?? []
        return result
    }
}

public enum WidgetProcessRanking: String, AppEnum {
    case app, cpu, memory
    public static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Ranking")
    public static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .app: "Use app settings", .cpu: "CPU", .memory: "Memory",
    ]
}

public enum WidgetProcessCount: String, AppEnum {
    case app, three, five, eight
    public static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Rows")
    public static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .app: "Use app settings", .three: "3 apps", .five: "5 apps", .eight: "8 apps",
    ]
    public var count: Int? {
        switch self {
        case .app: nil
        case .three: 3
        case .five: 5
        case .eight: 8
        }
    }
}

public struct TopAppsWidgetIntent: SnapshotConfigurationIntent {
    public static let title: LocalizedStringResource = "Widget top apps"
    @Parameter(title: "Ranking", default: .app) public var ranking: WidgetProcessRanking
    @Parameter(title: "Rows", default: .app) public var count: WidgetProcessCount
    public init() {}
    public var selection: WidgetInstanceSelection {
        var result = WidgetInstanceSelection()
        result.hardware.ranking = TopAppsRanking(rawValue: ranking.rawValue)
        result.hardware.count = count.count
        return result
    }
}
