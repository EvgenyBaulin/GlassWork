import Foundation

public struct SparkleUpdateSource: UpdateSource {
    public let id = UpdateSourceID.sparkle
    public let timeout: TimeInterval = 60
    public let catalog: any UpdateAppReading
    public let http: any UpdateHTTPReading
    public let requestLimit: Int
    private let batches = UpdateBatchCache()

    public init(
        catalog: any UpdateAppReading = UpdateAppCatalog(), http: any UpdateHTTPReading = UpdateHTTPClient(),
        requestLimit: Int = 20
    ) {
        self.catalog = catalog
        self.http = http
        self.requestLimit = max(0, requestLimit)
    }

    public func check() async throws -> [AvailableUpdate] {
        try await check(context: UpdateCheckContext())
    }

    public func check(context: UpdateCheckContext) async throws -> [AvailableUpdate] {
        var seen: Set<String> = []
        let apps = context.apps(using: catalog).filter {
            !$0.isAppStore && !$0.isHomebrew && $0.feedURL.map(UpdateHTTPClient.isHTTPS) == true
                && seen.insert($0.bundleID).inserted
        }
        let selected = await Set(batches.select(apps.map(\.bundleID), limit: requestLimit))
        var observations: [String: [AvailableUpdate]] = [:]
        var failures: [String] = []
        for app in apps where selected.contains(app.bundleID) {
            try Task.checkCancellation()
            guard let url = app.feedURL else { continue }
            do {
                let item = try await newestItem(at: url)
                observations[app.bundleID] = []
                if let item {
                    let useBuild = !item.build.isEmpty && !app.build.isEmpty
                    let installed = useBuild ? app.build : app.version
                    let latest = useBuild ? item.build : item.version
                    guard UpdateVersion.isNewer(latest, than: installed) else { continue }
                    observations[app.bundleID] = [AvailableUpdate(
                        id: "app:\(app.bundleID)", source: .sparkle, name: app.name,
                        installedVersion: app.version, latestVersion: item.version,
                        detail: item.build.isEmpty ? nil : "Build \(item.build)", action: .openApp(app.url)
                    )]
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                failures.append("\(app.name): \(error)")
            }
        }
        let updates = await batches.record(observations)
        if !failures.isEmpty { throw UpdateSourceFailure(updates: updates, messages: failures) }
        return updates
    }

    private func newestItem(at url: URL) async throws -> SparkleUpdateParser.Item? {
        let data = try await http.get(url, timeout: 8)
        return try autoreleasepool { try SparkleUpdateParser.newest(data) }
    }
}

public enum SparkleUpdateParser {
    public struct Item: Sendable, Equatable {
        public let version: String
        public let build: String
    }

    public static func newest(_ data: Data) throws -> Item? {
        let delegate = AppcastReader()
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = delegate
        guard parser.parse() else { throw UpdateError.invalidOutput("appcast") }
        return delegate.items.max {
            UpdateVersion.compare($0.build.isEmpty ? $0.version : $0.build, $1.build.isEmpty ? $1.version : $1.build)
                == .orderedAscending
        }
    }

    private final class AppcastReader: NSObject, XMLParserDelegate {
        var items: [Item] = []
        var insideItem = false
        var deltaDepth = 0
        var text = ""
        var version = ""
        var build = ""
        var supported = true

        func parser(
            _: XMLParser, didStartElement name: String, namespaceURI _: String?, qualifiedName _: String?,
            attributes: [String: String]
        ) {
            text = ""
            if name == "item" {
                insideItem = true
                version = ""
                build = ""
                supported = true
            }
            if name == "sparkle:deltas" { deltaDepth += 1 }
            guard insideItem, deltaDepth == 0, name == "enclosure" else { return }
            version = attributes["sparkle:shortVersionString"] ?? version
            build = attributes["sparkle:version"] ?? build
            if let system = attributes["sparkle:os"], system != "macos" { supported = false }
            if attributes["sparkle:deltaFrom"] != nil { supported = false }
        }

        func parser(_: XMLParser, foundCharacters string: String) { text += string }

        func parser(
            _: XMLParser, didEndElement name: String, namespaceURI _: String?, qualifiedName _: String?
        ) {
            if name == "sparkle:deltas" { deltaDepth -= 1 }
            guard insideItem, deltaDepth == 0 else { return }
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if name == "sparkle:version" { build = value }
            if name == "sparkle:shortVersionString" { version = value }
            if name == "sparkle:channel", !value.isEmpty { supported = false }
            if name == "item" {
                if supported, !build.isEmpty || !version.isEmpty {
                    items.append(Item(version: version.isEmpty ? build : version, build: build))
                }
                insideItem = false
            }
        }
    }
}
