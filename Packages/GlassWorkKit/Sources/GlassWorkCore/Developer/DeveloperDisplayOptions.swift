import Foundation

/// Typed projections over the existing string settings. Empty selections keep all collected sources.
public struct DeveloperDisplayOptions: Sendable, Equatable {
    public enum ContainerStatus: String, CaseIterable, Sendable {
        case all, running, stopped
    }

    public var repositories: [String]
    public var containerStatus: ContainerStatus
    public var containerIDs: [String]
    public var projects: [String]
    public var serverProjects: [String]
    public var allowedPorts: Set<Int>
    private var excludesAllPorts: Bool
    public var githubRepositories: [String]
    public var favouriteDevices: [String]
    public var runtimes: [String]

    public init(options: [String: String] = [:]) {
        repositories = Self.lines(options["shownRepositories"])
        containerStatus = ContainerStatus(rawValue: options["containerStatus"] ?? "") ?? .all
        containerIDs = Self.lines(options["containerIDs"])
        projects = Self.lines(options["containerProjects"])
        serverProjects = Self.lines(options["serverProjects"])
        excludesAllPorts = options["allowedPorts"] == "__none__"
        allowedPorts = Set(
            Self.lines(options["allowedPorts"]).compactMap(Int.init)
                .filter { (1 ... 65535).contains($0) }
        )
        githubRepositories = Self.lines(options["githubRepositories"])
        favouriteDevices = Self.lines(options["favouriteDevices"])
        runtimes = Self.lines(options["simulatorRuntimes"])
    }

    public static let keys = [
        "shownRepositories",
        "containerStatus",
        "containerIDs",
        "containerProjects",
        "serverProjects",
        "allowedPorts",
        "githubRepositories",
        "favouriteDevices",
        "simulatorRuntimes",
    ]

    public static func resetting(_ values: [String: String]) -> [String: String] {
        values.filter { !keys.contains($0.key) }
    }

    private static func lines(_ value: String?) -> [String] {
        var seen: Set<String> = []
        return (value ?? "").split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    public func git(_ reading: GitReading) -> GitReading {
        guard case let .repositories(rows) = reading, !repositories.isEmpty else { return reading }
        return .repositories(repositories.compactMap { id in rows.first { $0.path == id } })
    }

    public func docker(_ reading: DockerReading) -> DockerReading {
        guard case let .containers(rows, context) = reading else { return reading }
        return .containers(rows.filter { row in
            (containerStatus == .all || row.isRunning == (containerStatus == .running))
                && (containerIDs.isEmpty || containerIDs.contains(row.id))
                && (projects.isEmpty || row.project.map(projects.contains) == true)
        }, context: context)
    }

    public func servers(_ reading: DevServerReading) -> DevServerReading {
        guard case let .servers(rows) = reading else { return reading }
        return .servers(rows.filter {
            (serverProjects.isEmpty || serverProjects.contains($0.project))
                && (!excludesAllPorts && (allowedPorts.isEmpty || allowedPorts.contains($0.port)))
        })
    }

    public func includes(repository: String?) -> Bool {
        githubRepositories.isEmpty || repository.map { value in
            githubRepositories.contains { $0.caseInsensitiveCompare(value) == .orderedSame }
        } == true
    }

    public func github(_ reading: WidgetGitHub) -> WidgetGitHub {
        var result = reading
        result.requested = reading.requested.filter { includes(repository: $0.repository) }
        result.mine = reading.mine.filter { includes(repository: $0.repository) }
        return result
    }

    public func simulators(_ devices: [SimulatorDevice]) -> [SimulatorDevice] {
        let rows = devices.filter { (runtimes.isEmpty || runtimes.contains($0.runtime))
            && (favouriteDevices.isEmpty || favouriteDevices.contains($0.id))
        }
        guard !favouriteDevices.isEmpty else { return rows }
        return favouriteDevices.compactMap { id in rows.first { $0.id == id } }
    }
}
