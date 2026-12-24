import AppIntents
import Foundation

public struct HardwareWidgetChoice: Sendable, Equatable {
    public var id: String
    public var name: String
    public init(id: String, name: String) { self.id = id; self.name = name }
}

public enum HardwareWidgetCatalog {
    public static func sensors(_ snapshot: WidgetSnapshot) -> [HardwareWidgetChoice] {
        let sample = snapshot.instanceData?.hardware?.sensors ?? snapshot.sensors
        let averages: [SensorChoice] = [.averageCPU, .hottestCPU, .averageGPU, .averageSoC]
        return averages.filter { sample?.celsius(for: $0) != nil }.map {
            HardwareWidgetChoice(id: $0.rawValue, name: $0.rawValue)
        } + (sample?.readings ?? [])
            .map { HardwareWidgetChoice(id: SensorChoice.sensor($0.key).rawValue, name: $0.key) }
    }
}

public struct WidgetSensorEntity: AppEntity {
    public static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Temperature source")
    public static let defaultQuery = WidgetSensorQuery()
    public var id: String
    public var name: String
    public var isUnavailable = false
    public init(_ choice: HardwareWidgetChoice) { id = choice.id; name = choice.name }
    init(unavailableID: String) { id = unavailableID; name = ""; isUnavailable = true }
    public var displayRepresentation: DisplayRepresentation {
        if isUnavailable {
            DisplayRepresentation(title: "Use app settings", subtitle: "Source is no longer available")
        } else {
            switch id {
            case "avgCPU": DisplayRepresentation(title: "Average CPU")
            case "maxCPU": DisplayRepresentation(title: "Hottest CPU")
            case "avgGPU": DisplayRepresentation(title: "Average GPU")
            case "avgSoC": DisplayRepresentation(title: "Average SoC")
            default: DisplayRepresentation(title: "\(name)")
            }
        }
    }
}

public struct WidgetSensorQuery: EntityQuery {
    private var store: SnapshotStore
    public init() { store = SnapshotStore() }
    public init(store: SnapshotStore) { self.store = store }
    public func suggestedEntities() async throws -> [WidgetSensorEntity] {
        guard let snapshot = store.read(WidgetSnapshot.self, for: WidgetSnapshot.key) else { return [] }
        let choices = HardwareWidgetCatalog.sensors(snapshot)
        return choices.map(WidgetSensorEntity.init)
    }

    public func entities(for identifiers: [String]) async throws -> [WidgetSensorEntity] {
        let choices = try await suggestedEntities()
        return identifiers.map { id in choices.first { $0.id == id } ?? WidgetSensorEntity(unavailableID: id) }
    }
}

public struct WidgetVolumeEntity: AppEntity {
    public static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Volume")
    public static let defaultQuery = WidgetVolumeQuery()
    public var id: String
    public var name: String
    public var isUnavailable = false
    public init(_ choice: HardwareWidgetChoice) { id = choice.id; name = choice.name }
    init(unavailableID: String) { id = unavailableID; name = ""; isUnavailable = true }
    public var displayRepresentation: DisplayRepresentation {
        if isUnavailable {
            DisplayRepresentation(title: "Use app settings", subtitle: "Source is no longer available")
        } else {
            DisplayRepresentation(title: "\(name)")
        }
    }
}

public struct WidgetVolumeQuery: EntityQuery {
    private var store: SnapshotStore
    public init() { store = SnapshotStore() }
    public init(store: SnapshotStore) { self.store = store }
    public func suggestedEntities() async throws -> [WidgetVolumeEntity] {
        guard let snapshot = store.read(WidgetSnapshot.self, for: WidgetSnapshot.key) else { return [] }
        let choices = snapshot.volumes.map { HardwareWidgetChoice(id: $0.selectionID, name: $0.name) }
        return choices.map(WidgetVolumeEntity.init)
    }

    public func entities(for identifiers: [String]) async throws -> [WidgetVolumeEntity] {
        let choices = try await suggestedEntities()
        return identifiers.map { id in choices.first { $0.id == id } ?? WidgetVolumeEntity(unavailableID: id) }
    }
}

public struct WidgetInterfaceEntity: AppEntity {
    public static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Network interface")
    public static let defaultQuery = WidgetInterfaceQuery()
    public var id: String
    public var name: String
    public var isUnavailable = false
    public init(_ choice: HardwareWidgetChoice) { id = choice.id; name = choice.name }
    init(unavailableID: String) { id = unavailableID; name = ""; isUnavailable = true }
    public var displayRepresentation: DisplayRepresentation {
        if isUnavailable {
            DisplayRepresentation(title: "Use app settings", subtitle: "Source is no longer available")
        } else {
            DisplayRepresentation(title: "\(name)")
        }
    }
}

public struct WidgetInterfaceQuery: EntityQuery {
    private var store: SnapshotStore
    public init() { store = SnapshotStore() }
    public init(store: SnapshotStore) { self.store = store }
    public func suggestedEntities() async throws -> [WidgetInterfaceEntity] {
        guard let snapshot = store.read(WidgetSnapshot.self, for: WidgetSnapshot.key) else { return [] }
        let choices = (snapshot.instanceData?.hardware?.network ?? snapshot.network)?.interfaces
            .map { HardwareWidgetChoice(
                id: $0.name,
                name: $0.name
            ) } ?? []
        return choices.map(WidgetInterfaceEntity.init)
    }

    public func entities(for identifiers: [String]) async throws -> [WidgetInterfaceEntity] {
        let choices = try await suggestedEntities()
        return identifiers.map { id in choices.first { $0.id == id } ?? WidgetInterfaceEntity(unavailableID: id) }
    }
}

public struct WidgetAccessoryEntity: AppEntity {
    public static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Accessory")
    public static let defaultQuery = WidgetAccessoryQuery()
    public var id: String
    public var name: String
    public var isUnavailable = false
    public init(_ choice: HardwareWidgetChoice) { id = choice.id; name = choice.name }
    init(unavailableID: String) { id = unavailableID; name = ""; isUnavailable = true }
    public var displayRepresentation: DisplayRepresentation {
        if isUnavailable {
            DisplayRepresentation(title: "Use app settings", subtitle: "Source is no longer available")
        } else {
            DisplayRepresentation(title: "\(name)")
        }
    }
}

public struct WidgetAccessoryQuery: EntityQuery {
    private var store: SnapshotStore
    public init() { store = SnapshotStore() }
    public init(store: SnapshotStore) { self.store = store }
    public func suggestedEntities() async throws -> [WidgetAccessoryEntity] {
        guard let snapshot = store.read(WidgetSnapshot.self, for: WidgetSnapshot.key) else { return [] }
        let choices = (snapshot.instanceData?.hardware?.devices ?? snapshot.devices ?? []).map { HardwareWidgetChoice(
            id: $0.id,
            name: $0.name
        ) }
        return choices.map(WidgetAccessoryEntity.init)
    }

    public func entities(for identifiers: [String]) async throws -> [WidgetAccessoryEntity] {
        let choices = try await suggestedEntities()
        return identifiers.map { id in choices.first { $0.id == id } ?? WidgetAccessoryEntity(unavailableID: id) }
    }
}
