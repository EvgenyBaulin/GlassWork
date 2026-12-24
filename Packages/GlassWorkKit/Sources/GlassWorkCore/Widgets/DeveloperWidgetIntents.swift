import AppIntents
import Foundation

/// Sources are catalogued by the host; the extension reads only its shared snapshot.
public struct WidgetRepositoryEntity: AppEntity {
    public static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Repository")
    public static let defaultQuery = WidgetRepositoryQuery()
    public var id: String
    public var name: String
    public var unavailable: Bool

    public init(id: String, name: String, unavailable: Bool = false) {
        self.id = id
        self.name = name
        self.unavailable = unavailable
    }

    public var displayRepresentation: DisplayRepresentation {
        unavailable ? DisplayRepresentation(title: "Use app settings", subtitle: "Source is no longer available")
            : DisplayRepresentation(title: "\(name)", subtitle: "\(id)")
    }
}

public struct WidgetRepositoryQuery: EntityQuery {
    private var store: SnapshotStore
    public init() { store = SnapshotStore() }
    public init(store: SnapshotStore) { self.store = store }

    public func suggestedEntities() async throws -> [WidgetRepositoryEntity] {
        let source = store.read(WidgetSnapshot.self, for: WidgetSnapshot.key)
        return (source?.instanceData?.repositories ?? source?.git?.repositories ?? []).map {
            WidgetRepositoryEntity(id: $0.path, name: $0.name)
        }
    }

    public func entities(for identifiers: [String]) async throws -> [WidgetRepositoryEntity] {
        let rows = try await suggestedEntities()
        return identifiers.map { id in
            rows.first { $0.id == id } ?? WidgetRepositoryEntity(id: id, name: "", unavailable: true)
        }
    }
}

public struct GitWidgetIntent: SnapshotConfigurationIntent {
    public static let title: LocalizedStringResource = "Widget repositories"
    @Parameter(title: "Repositories") public var repositories: [WidgetRepositoryEntity]?
    public init() {}
    public var selection: WidgetInstanceSelection {
        var result = WidgetInstanceSelection()
        result.repositoryIDs = repositories?.map(\.id) ?? []
        return result
    }
}
