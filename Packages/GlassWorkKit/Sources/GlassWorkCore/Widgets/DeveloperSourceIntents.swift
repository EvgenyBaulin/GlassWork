import AppIntents
import Foundation

public struct WidgetContainerEntity: AppEntity {
    public static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Container")
    public static let defaultQuery = WidgetContainerQuery()
    public var id: String
    public var name: String
    public var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
    public init(id: String, name: String) { self.id = id; self.name = name }
}

public struct WidgetContainerQuery: EntityQuery {
    private var store: SnapshotStore
    public init() { store = SnapshotStore() }
    public init(store: SnapshotStore) { self.store = store }
    public func suggestedEntities() async throws -> [WidgetContainerEntity] {
        let source = store.read(WidgetSnapshot.self, for: WidgetSnapshot.key)
        let rows: [(String, String)] = (source?.instanceData?.containers ?? source?.docker?.containers ?? []).map { (
            $0.id,
            $0.name
        ) }
        return rows.map { WidgetContainerEntity(id: $0.0, name: $0.1) }
    }

    public func entities(for identifiers: [String]) async throws -> [WidgetContainerEntity] {
        let rows = try await suggestedEntities()
        return identifiers.map { id in
            rows.first { $0.id == id } ?? WidgetContainerEntity(
                id: id,
                name: String(localized: "Source is no longer available")
            )
        }
    }
}

public enum WidgetContainerStatus: String, AppEnum {
    case app, all, running, stopped
    public static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Container status")
    public static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .app: "Use app settings", .all: "All", .running: "Running", .stopped: "Stopped",
    ]
}

public struct ContainerWidgetIntent: SnapshotConfigurationIntent {
    public static let title: LocalizedStringResource = "Container selection"
    @Parameter(title: "Container") public var sources: [WidgetContainerEntity]?
    @Parameter(title: "Container status", default: .app) public var status: WidgetContainerStatus
    public init() {}
    public var selection: WidgetInstanceSelection {
        var result = WidgetInstanceSelection()
        result.containerIDs = sources?.map(\.id) ?? []
        result.containerStatus = status == .app ? nil : status.rawValue
        return result
    }
}

public struct WidgetServerEntity: AppEntity {
    public static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Server")
    public static let defaultQuery = WidgetServerQuery()
    public var id: String
    public var name: String
    public var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
    public init(id: String, name: String) { self.id = id; self.name = name }
}

public struct WidgetServerQuery: EntityQuery {
    private var store: SnapshotStore
    public init() { store = SnapshotStore() }
    public init(store: SnapshotStore) { self.store = store }
    public func suggestedEntities() async throws -> [WidgetServerEntity] {
        let source = store.read(WidgetSnapshot.self, for: WidgetSnapshot.key)
        let rows: [(String, String)] = (source?.instanceData?.servers ?? source?.devServers?.servers ?? []).map { (
            String($0.port),
            $0.project + ":" + String($0.port)
        ) }
        return rows.map { WidgetServerEntity(id: $0.0, name: $0.1) }
    }

    public func entities(for identifiers: [String]) async throws -> [WidgetServerEntity] {
        let rows = try await suggestedEntities()
        return identifiers.map { id in
            rows.first { $0.id == id } ?? WidgetServerEntity(
                id: id,
                name: String(localized: "Source is no longer available")
            )
        }
    }
}

public struct ServerWidgetIntent: SnapshotConfigurationIntent {
    public static let title: LocalizedStringResource = "Server selection"
    @Parameter(title: "Server") public var sources: [WidgetServerEntity]?
    public init() {}
    public var selection: WidgetInstanceSelection {
        var result = WidgetInstanceSelection()
        result.serverPorts = sources?.map(\.id) ?? []
        return result
    }
}

public struct WidgetRemoteRepositoryEntity: AppEntity {
    public static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "GitHub repository")
    public static let defaultQuery = WidgetRemoteRepositoryQuery()
    public var id: String
    public var name: String
    public var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
    public init(id: String, name: String) { self.id = id; self.name = name }
}

public struct WidgetRemoteRepositoryQuery: EntityQuery {
    private var store: SnapshotStore
    public init() { store = SnapshotStore() }
    public init(store: SnapshotStore) { self.store = store }
    public func suggestedEntities() async throws -> [WidgetRemoteRepositoryEntity] {
        let source = store.read(WidgetSnapshot.self, for: WidgetSnapshot.key)
        let rows: [(String, String)] =
            Array(Set(
                (source?.instanceData?.github?.mine ?? source?.github?.mine ?? [])
                    .map(\.repository) + (source?.instanceData?.github?.requested ?? source?.github?.requested ?? [])
                    .map(\.repository) + (source?.instanceData?.reviews ?? source?.reviews ?? [])
                    .map(\.repository) + (source?.instanceData?.runs ?? source?.runs ?? [])
                    .compactMap(\.repository)
            )).sorted().map { (
                $0,
                $0
            ) }
        return rows.map { WidgetRemoteRepositoryEntity(id: $0.0, name: $0.1) }
    }

    public func entities(for identifiers: [String]) async throws -> [WidgetRemoteRepositoryEntity] {
        let rows = try await suggestedEntities()
        return identifiers.map { id in
            rows.first { $0.id == id } ?? WidgetRemoteRepositoryEntity(
                id: id,
                name: String(localized: "Source is no longer available")
            )
        }
    }
}

public struct RemoteRepositoryWidgetIntent: SnapshotConfigurationIntent {
    public static let title: LocalizedStringResource = "GitHub repository selection"
    @Parameter(title: "GitHub repository") public var sources: [WidgetRemoteRepositoryEntity]?
    public init() {}
    public var selection: WidgetInstanceSelection {
        var result = WidgetInstanceSelection()
        result.remoteRepositoryIDs = sources?.map(\.id) ?? []
        return result
    }
}

public extension WidgetInstanceSelection {
    func projectDeveloper(_ source: WidgetSnapshot) -> WidgetSnapshot {
        var result = source
        let containerRows = source.instanceData?.containers ?? source.docker?.containers ?? []
        if !containerIDs.isEmpty || containerStatus != nil,
           Set(containerIDs).isSubset(of: Set(containerRows.map(\.id)))
        {
            let options = DeveloperDisplayOptions(options: [
                "containerIDs": containerIDs.joined(separator: "\n"),
                "containerStatus": containerStatus ?? source.instanceData?.containerStatus ?? "all",
            ])
            if let reading = source.docker, case let .containers(_, context) = reading {
                result.docker = options.docker(.containers(containerRows, context: context))
            }
        }
        let serverRows = source.instanceData?.servers ?? source.devServers?.servers ?? []
        if !serverPorts.isEmpty, Set(serverPorts).isSubset(of: Set(serverRows.map { String($0.port) })) {
            result.devServers = DeveloperDisplayOptions(options: ["allowedPorts": serverPorts.joined(separator: "\n")])
                .servers(.servers(serverRows))
        }
        let github = source.instanceData?.github ?? source.github
        let reviews = source.instanceData?.reviews ?? source.reviews
        let runs = source.instanceData?.runs ?? source.runs
        let known = Set(
            (github?.mine ?? []).map(\.repository) + (github?.requested ?? [])
                .map(\.repository)
                + reviews.map(\.repository) + runs.compactMap(\.repository)
        )
        if !remoteRepositoryIDs.isEmpty, Set(remoteRepositoryIDs).isSubset(of: known) {
            let options =
                DeveloperDisplayOptions(options: ["githubRepositories": remoteRepositoryIDs.joined(separator: "\n")])
            result.github = github.map(options.github)
            result.reviews = reviews.filter { options.includes(repository: $0.repository) }
            result.runs = runs.filter { options.includes(repository: $0.repository) }
        }
        return result
    }
}
