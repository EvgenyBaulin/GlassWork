import Foundation

public struct PipxUpdateSource: UpdateSource {
    public let id = UpdateSourceID.pipx
    public let timeout: TimeInterval = 45
    public let commands: UpdateCommandReader
    public let http: any UpdateHTTPReading
    public let requestLimit: Int
    private let batches = UpdateBatchCache()

    public init(
        commands: UpdateCommandReader = UpdateCommandReader(), http: any UpdateHTTPReading = UpdateHTTPClient(),
        requestLimit: Int = 10
    ) {
        self.commands = commands
        self.http = http
        self.requestLimit = max(0, requestLimit)
    }

    public struct Package: Sendable, Equatable {
        public let environment: String
        public let name: String
        public let version: String
    }

    public func check() async throws -> [AvailableUpdate] {
        let packages = try await installedPackages()
        var observations: [String: [AvailableUpdate]] = [:]
        var failures: [String] = []
        let selected = await Set(batches.select(packages.map(\.environment), limit: requestLimit))
        for package in packages where selected.contains(package.environment) {
            try Task.checkCancellation()
            do {
                let url = URL(string: "https://pypi.org/pypi")!.appending(path: package.name).appending(path: "json")
                let latest = try await latestVersion(at: url)
                observations[package.environment] = []
                guard UpdateVersion.isNewer(latest, than: package.version) else { continue }
                observations[package.environment] = [AvailableUpdate(
                    id: "pipx:\(package.environment)", source: .pipx, name: package.name,
                    installedVersion: package.version, latestVersion: latest,
                    action: .command(
                        argv: [commands.resolve("pipx") ?? "pipx", "upgrade", package.environment], needsTerminal: false
                    ),
                    deduplicationKeys: ["package:pypi:\(Self.normalizedName(package.name))"]
                )]
            } catch is CancellationError {
                throw CancellationError()
            } catch { failures.append("\(package.name): \(error)") }
        }
        let updates = await batches.record(observations)
        if !failures.isEmpty { throw UpdateSourceFailure(updates: updates, messages: failures) }
        return updates
    }

    private func installedPackages() async throws -> [Package] {
        guard let output = try await commands.read("pipx", ["list", "--json"]) else { return [] }
        return try autoreleasepool { try Self.parse(Data(output.utf8)) }
    }

    private func latestVersion(at url: URL) async throws -> String {
        let data = try await http.get(url, timeout: 6)
        return try autoreleasepool { try Self.parseLatest(data) }
    }

    private struct Snapshot: Decodable {
        let venvs: [String: Environment]
    }

    private struct Environment: Decodable {
        let metadata: Metadata
    }

    private struct Metadata: Decodable {
        let mainPackage: MainPackage
    }

    private struct MainPackage: Decodable {
        let package: String
        let packageVersion: String
        let packageOrUrl: String?
    }

    public static func parse(_ data: Data) throws -> [Package] {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(Snapshot.self, from: data).venvs.sorted { $0.key < $1.key }
            .compactMap { name, value in
                let package = value.metadata.mainPackage
                // Direct URL, editable, and local installations have no reliable registry upgrade target.
                if let origin = package.packageOrUrl,
                   origin.contains(":") || origin.contains("/") || origin.hasPrefix(".") { return nil }
                return Package(environment: name, name: package.package, version: package.packageVersion)
            }
    }

    private struct Response: Decodable { let info: Info }
    private struct Info: Decodable { let version: String }

    public static func parseLatest(_ data: Data) throws -> String {
        try JSONDecoder().decode(Response.self, from: data).info.version
    }

    public static func normalizedName(_ name: String) -> String {
        name.lowercased().replacingOccurrences(of: "[-_.]+", with: "-", options: .regularExpression)
    }
}
