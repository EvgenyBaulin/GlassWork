import Foundation

public struct AppStoreUpdateSource: UpdateSource {
    public let id = UpdateSourceID.appStore
    public let timeout: TimeInterval = 60
    public let commands: UpdateCommandReader
    public let http: any UpdateHTTPReading
    public let catalog: any UpdateAppReading
    public let region: String
    public let requestLimit: Int
    private let batches = UpdateBatchCache()

    public init(
        commands: UpdateCommandReader = UpdateCommandReader(), http: any UpdateHTTPReading = UpdateHTTPClient(),
        catalog: any UpdateAppReading = UpdateAppCatalog(), region: String = Locale.current.region?.identifier ?? "US",
        requestLimit: Int = 20
    ) {
        self.commands = commands
        self.http = http
        self.catalog = catalog
        self.region = region
        self.requestLimit = max(0, requestLimit)
    }

    public func check() async throws -> [AvailableUpdate] {
        try await check(context: UpdateCheckContext())
    }

    public func check(context: UpdateCheckContext) async throws -> [AvailableUpdate] {
        if let output = try await commands
            .read("mas", ["outdated"]) { return autoreleasepool { Self.parseOutdated(output) } }
        var observations: [String: [AvailableUpdate]] = [:]
        var failures: [String] = []
        var seen: Set<String> = []
        // Use one bundle ID per lookup; batching is documented for numeric IDs.
        let apps = context.apps(using: catalog).filter { $0.isAppStore && seen.insert($0.bundleID).inserted }
        let selected = await Set(batches.select(apps.map(\.bundleID), limit: requestLimit))
        for app in apps where selected.contains(app.bundleID) {
            try Task.checkCancellation()
            var components = URLComponents(string: "https://itunes.apple.com/lookup")!
            components.queryItems = [
                URLQueryItem(name: "bundleId", value: app.bundleID), URLQueryItem(name: "country", value: region),
            ]
            do {
                observations[app.bundleID] = try await lookup(components.url!, app: app)
            } catch is CancellationError {
                throw CancellationError()
            } catch { failures.append("\(app.name): \(error)") }
        }
        let updates = await batches.record(observations)
        if !failures.isEmpty { throw UpdateSourceFailure(updates: updates, messages: failures) }
        return updates
    }

    private func lookup(_ url: URL, app: InstalledUpdateApp) async throws -> [AvailableUpdate] {
        let data = try await http.get(url, timeout: 8)
        return try autoreleasepool { try Self.parseLookup(data, app: app) }
    }

    public static func parseOutdated(_ output: String) -> [AvailableUpdate] {
        output.components(separatedBy: .newlines).compactMap { line in
            let pattern = #"^\s*(\d+)\s+(.+?)\s+\(([^()]+?)\s+->\s+([^()]+?)\)\s*$"#
            guard let match = line.range(of: pattern, options: .regularExpression) else { return nil }
            let text = String(line[match]).trimmingCharacters(in: .whitespaces)
            guard let split = text.firstIndex(where: \.isWhitespace),
                  let open = text.lastIndex(of: "(") else { return nil }
            let storeID = String(text[..<split])
            let name = text[split ..< open].trimmingCharacters(in: .whitespaces)
            let versions = text[text.index(after: open)...].dropLast().components(separatedBy: " -> ")
            guard versions.count == 2,
                  let url = URL(string: "https://apps.apple.com/app/id\(storeID)") else { return nil }
            return AvailableUpdate(
                id: "store:\(storeID)", source: .appStore, name: name,
                installedVersion: versions[0], latestVersion: versions[1], action: .openURL(url)
            )
        }
    }

    private struct Lookup: Decodable {
        let results: [Entry]
    }

    private struct Entry: Decodable {
        let bundleId: String
        let version: String
        let trackViewUrl: String
        let trackId: Int?
    }

    public static func parseLookup(_ data: Data, app: InstalledUpdateApp) throws -> [AvailableUpdate] {
        let lookup = try JSONDecoder().decode(Lookup.self, from: data)
        guard let entry = lookup.results.first(where: { $0.bundleId == app.bundleID }),
              UpdateVersion.isNewer(entry.version, than: app.version), let url = URL(string: entry.trackViewUrl),
              UpdateHTTPClient.isHTTPS(url)
        else { return [] }
        return [AvailableUpdate(
            id: entry.trackId.map { "store:\($0)" } ?? "app:\(app.bundleID)", source: .appStore, name: app.name,
            installedVersion: app.version, latestVersion: entry.version, action: .openURL(url),
            deduplicationKeys: ["app:\(app.bundleID)"]
        )]
    }
}
