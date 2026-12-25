import CryptoKit
import Foundation
import NetGuardCore
import Observation
import os

/// Site lists (`geosite:` rules) downloaded by the app and kept on disk. The network filter has no
/// network access: it only receives the expanded rules inside the snapshot.
///
/// - Every list the rules refer to, with the lists it includes, is refreshed with conditional requests.
/// - A failed download keeps the last good copy; a list never downloaded contributes nothing.
/// - Files nothing refers to any more are deleted after a refresh.
/// The part of a GitHub git tree answer that is used.
private struct GitTree: Decodable {
    struct Item: Decodable {
        var path: String
        var type: String
    }

    var tree: [Item]
}

@MainActor @Observable
public final class SiteListStore {
    public struct Info: Equatable, Sendable {
        /// When the list was last confirmed up to date; nil if never downloaded.
        public var checkedAt: Date?
        /// Number of rules the list expands to; nil if never downloaded.
        public var entryCount: Int?
        /// The last attempt to refresh it failed.
        public var failed: Bool
    }

    struct Meta: Codable, Equatable {
        var etag: String?
        var lastModified: String?
        var checkedAt: Date
        var byteSize: Int?
        var sha256: String?
    }

    private struct CatalogFile: Codable {
        var fetchedAt: Date
        var names: [String]
    }

    public static let maxFileBytes = 4_000_000
    public static let maxLists = 300
    public static let requestTimeout: Duration = .seconds(20)
    public static let catalogMaxAge: TimeInterval = 24 * 3600
    /// After this many network errors in a row a refresh stops instead of waiting for every timeout.
    static let maxConsecutiveErrors = 3

    /// Common lists offered while the full list of names has not been downloaded.
    public static let fallbackNames = [
        "amazon", "apple", "bilibili", "bing", "cloudflare", "discord", "dropbox", "facebook", "github",
        "google", "instagram", "linkedin", "meta", "microsoft", "netflix", "openai", "paypal", "reddit",
        "signal", "slack", "spotify", "steam", "telegram", "tiktok", "twitch", "twitter", "whatsapp",
        "wikimedia", "youtube", "zoom", "category-ads", "category-ads-all", "category-social-media-!cn",
        "category-dev", "category-entertainment", "category-games", "category-news", "category-porn",
        "category-vpnservices", "geolocation-!cn", "geolocation-cn", "private",
    ]

    /// Called after the downloaded data changed, so rules can be rebuilt.
    @ObservationIgnored public var onChange: (() -> Void)?

    public private(set) var isRefreshing = false
    /// When the last refresh pass finished (successful or not).
    public private(set) var lastRefreshAt: Date?
    public private(set) var failedNames: Set<String> = []
    public private(set) var availableNames: [String] = SiteListStore.fallbackNames.sorted()
    public private(set) var catalogFetchedAt: Date?
    /// Bumped whenever downloaded data or metadata changes, so views refresh.
    public private(set) var revision = 0

    @ObservationIgnored private let directory: URL
    @ObservationIgnored private let fetcher: any NetGuardCore.HTTPFetching
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private let dataURL: URL
    @ObservationIgnored private let indexURL: URL
    @ObservationIgnored private var files: [String: SiteListFile] = [:]
    @ObservationIgnored private var meta: [String: Meta] = [:]
    @ObservationIgnored private var expansionCache: [String: SiteListExpander.Result] = [:]
    @ObservationIgnored private var running: Task<Void, Never>?
    @ObservationIgnored private var schedule: Task<Void, Never>?
    @ObservationIgnored private var intervalMinutes = GuardSettings.defaultListRefreshMinutes
    @ObservationIgnored private var lastAttemptAt: Date?
    @ObservationIgnored private var referencesProvider: () -> [SiteListReference] = { [] }
    @ObservationIgnored private let log = Logger(subsystem: "io.github.evgenybaulin.GlassWork", category: "netguard")

    public static var defaultDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "GlassWork/netguard-lists")
    }

    public init(
        directory: URL = SiteListStore.defaultDirectory,
        fetcher: any NetGuardCore.HTTPFetching = NetGuardCore.URLSessionFetcher(),
        now: @escaping @Sendable () -> Date = Date.init,
        dataURL: URL = SiteListSource.dataURL,
        indexURL: URL = SiteListSource.indexURL
    ) {
        self.directory = directory
        self.fetcher = fetcher
        self.now = now
        self.dataURL = dataURL
        self.indexURL = indexURL
        loadFromDisk()
    }

    // MARK: Reading

    public func isDownloaded(_ name: String) -> Bool {
        files[name] != nil
    }

    public func info(for name: String) -> Info {
        _ = revision // views that show this refresh when a pass finishes
        guard files[name] != nil
        else { return Info(checkedAt: nil, entryCount: nil, failed: failedNames.contains(name)) }
        return Info(
            checkedAt: meta[name]?.checkedAt,
            entryCount: expansion(of: SiteListReference(name: name)).rules.count,
            failed: failedNames.contains(name)
        )
    }

    /// Rule lines of every reference in the rule text, by `SiteListReference.key`.
    public func expansions(forRules text: String) -> [String: [String]] {
        var result: [String: [String]] = [:]
        for reference in RuleSet.listReferences(in: text) {
            result[reference.key] = expansion(of: reference).rules
        }
        return result
    }

    /// A referenced list (or one it includes) is not downloaded, failed its last refresh, or was cut short.
    public func expansionProblems(forRules text: String) -> Bool {
        RuleSet.listReferences(in: text).contains { reference in
            let result = expansion(of: reference)
            return !result.missing.isEmpty || result.truncated || failedNames.contains(reference.name)
        }
    }

    /// Part of the domains the rule text names is unknown: a list (or one it includes) is not on disk, cannot
    /// be read or was cut short. A list kept from before a failed refresh is still known.
    public func incompleteExpansion(forRules text: String) -> Bool {
        RuleSet.listReferences(in: text).contains { reference in
            let result = expansion(of: reference)
            return !result.missing.isEmpty || result.truncated
        }
    }

    /// References in the rule text whose list is not downloaded.
    public func missingReferences(in text: String) -> [SiteListReference] {
        RuleSet.listReferences(in: text).filter { files[$0.name] == nil }
    }

    private func expansion(of reference: SiteListReference) -> SiteListExpander.Result {
        if let cached = expansionCache[reference.key] {
            return cached
        }
        let result = SiteListExpander.expand(reference, files: files)
        expansionCache[reference.key] = result
        return result
    }

    // MARK: Refreshing

    /// Refreshes the lists the references need, with their includes. With `onlyMissing`, lists already on
    /// disk are not asked again. Calls made while a refresh runs wait for it, then run themselves.
    public func refresh(_ references: [SiteListReference], onlyMissing: Bool = false) async {
        while let current = running {
            await current.value
        }
        let task = Task {
            await self.run(references, onlyMissing: onlyMissing)
            self.running = nil
        }
        running = task
        await task.value
    }

    private func run(_ references: [SiteListReference], onlyMissing: Bool) async {
        isRefreshing = true
        lastAttemptAt = now()
        defer {
            isRefreshing = false
            lastRefreshAt = now()
        }
        var changed = false
        let failedBefore = failedNames
        var visited = Set<String>()
        var queue = Array(references.map(\.name).reversed())
        var errorsInRow = 0
        while let name = queue.popLast(), visited.count < Self.maxLists {
            guard visited.insert(name).inserted else { continue }
            if !(onlyMissing && files[name] != nil) {
                switch await fetchList(name) {
                case .updated:
                    changed = true
                    errorsInRow = 0
                case .notModified:
                    errorsInRow = 0
                case .rejected:
                    errorsInRow = 0
                case .networkError:
                    errorsInRow += 1
                }
                if errorsInRow >= Self.maxConsecutiveErrors || Task.isCancelled { break }
            }
            if let file = files[name] {
                queue += file.includes.map(\.reference.name).reversed()
            }
        }
        pruneUnused(keeping: references)
        revision += 1
        if changed {
            expansionCache.removeAll()
        }
        // A list that started or stopped failing changes the "rules have problems" flag.
        if changed || failedNames != failedBefore {
            onChange?()
        }
        saveMeta()
    }

    private enum FetchResult { case updated, notModified, rejected, networkError }

    private func fetchList(_ name: String) async -> FetchResult {
        guard let url = SiteListName.url(for: name, base: dataURL) else { return .rejected }
        var headers: [String: String] = [:]
        if files[name] != nil, let known = meta[name] {
            if let etag = known.etag { headers["If-None-Match"] = etag }
            if let modified = known.lastModified { headers["If-Modified-Since"] = modified }
        }
        let reply: HTTPReply
        do {
            reply = try await fetcher.get(url, headers: headers, timeout: Self.requestTimeout)
        } catch {
            failedNames.insert(name)
            log
                .info(
                    "netguard lists: \(name, privacy: .public) failed: \(error.localizedDescription, privacy: .public)"
                )
            return .networkError
        }
        switch reply.status {
        case 304 where files[name] != nil:
            meta[name]?.checkedAt = now()
            failedNames.remove(name)
            return .notModified
        case 200:
            guard reply.body.count <= Self.maxFileBytes, let text = String(data: reply.body, encoding: .utf8) else {
                failedNames.insert(name)
                return .rejected
            }
            let file = SiteListFile.parse(text)
            // An empty answer (an error page, a truncated file) never replaces a list that has content.
            if file.entries.isEmpty, file.includes.isEmpty, let old = files[name],
               !(old.entries.isEmpty && old.includes.isEmpty)
            {
                failedNames.insert(name)
                return .rejected
            }
            let changed = files[name] != file
            files[name] = file
            meta[name] = Meta(
                etag: reply.etag, lastModified: reply.lastModified, checkedAt: now(),
                byteSize: reply.body.count, sha256: Self.digest(reply.body)
            )
            failedNames.remove(name)
            writeList(name, data: reply.body)
            return changed ? .updated : .notModified
        default:
            failedNames.insert(name)
            return .rejected
        }
    }

    // MARK: Schedule

    /// The delay before the next scheduled refresh: the interval counted from the last attempt, at least 1 s.
    static func nextDelay(lastAttempt: Date?, minutes: Int, now: Date) -> Duration {
        let interval = TimeInterval(minutes * 60)
        guard let last = lastAttempt else { return .seconds(interval) }
        return .seconds(max(1, last.addingTimeInterval(interval).timeIntervalSince(now)))
    }

    /// Refreshes on a timer. `references` is read at every refresh, so the rules may change meanwhile.
    public func startSchedule(minutes: Int, references: @escaping () -> [SiteListReference]) {
        intervalMinutes = minutes
        referencesProvider = references
        restartSchedule()
    }

    /// Changes the interval; the next refresh counts from the last attempt.
    public func setInterval(minutes: Int) {
        guard minutes != intervalMinutes else { return }
        intervalMinutes = minutes
        if schedule != nil {
            restartSchedule()
        }
    }

    /// Stops the timer (sleep). `resume()` starts it again.
    public func pause() {
        schedule?.cancel()
        schedule = nil
    }

    public func resume() {
        restartSchedule()
    }

    private func restartSchedule() {
        schedule?.cancel()
        schedule = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let delay = Self.nextDelay(lastAttempt: lastAttemptAt, minutes: intervalMinutes, now: now())
                try? await Task.sleep(for: delay)
                guard !Task.isCancelled else { return }
                await refresh(referencesProvider())
                await refreshCatalogIfOld()
            }
        }
    }

    /// Stops all work; the store can be dropped afterwards.
    public func stop() {
        pause()
        running?.cancel()
    }

    // MARK: Catalog

    /// Downloads the names of the available lists when the stored copy is older than a day.
    public func refreshCatalogIfOld() async {
        if let fetched = catalogFetchedAt, now().timeIntervalSince(fetched) < Self.catalogMaxAge {
            return
        }
        await refreshCatalog()
    }

    public func refreshCatalog() async {
        guard let reply = try? await fetcher.get(
                  indexURL,
                  headers: ["Accept": "application/vnd.github+json"],
                  timeout: Self.requestTimeout
              ),
              reply.status == 200, reply.body.count <= 4 * Self.maxFileBytes,
              let names = Self.parseIndex(reply.body), !names.isEmpty
        else { return }
        availableNames = names
        catalogFetchedAt = now()
        let file = CatalogFile(fetchedAt: now(), names: names)
        write(try? Self.encoder.encode(file), to: "_index.json")
    }

    /// Names of the files in a GitHub git tree answer, valid ones only, sorted.
    static func parseIndex(_ data: Data) -> [String]? {
        guard let tree = try? JSONDecoder().decode(GitTree.self, from: data) else { return nil }
        return tree.tree.filter { $0.type == "blob" && SiteListName.isValid($0.path) }.map(\.path).sorted()
    }

    // MARK: Disk

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    private func loadFromDisk() {
        let manager = FileManager.default
        if let data = try? Data(contentsOf: directory.appending(path: "_meta.json")),
           let stored = try? Self.decoder.decode([String: Meta].self, from: data)
        {
            meta = stored
        }
        if let data = try? Data(contentsOf: directory.appending(path: "_index.json")),
           let stored = try? Self.decoder.decode(CatalogFile.self, from: data), !stored.names.isEmpty
        {
            availableNames = stored.names
            catalogFetchedAt = stored.fetchedAt
        }
        let names = (try? manager.contentsOfDirectory(atPath: directory.path)) ?? []
        for fileName in names where fileName.hasSuffix(".txt") {
            let name = String(fileName.dropLast(4))
            guard SiteListName.isValid(name),
                  let data = try? Data(contentsOf: directory.appending(path: fileName)),
                  cacheIsComplete(data, metadata: meta[name]),
                  let text = String(data: data, encoding: .utf8)
            else { continue }
            files[name] = SiteListFile.parse(text)
        }
    }

    private static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func cacheIsComplete(_ data: Data, metadata: Meta?) -> Bool {
        if metadata?.byteSize != nil || metadata?.sha256 != nil {
            guard let size = metadata?.byteSize, let hash = metadata?.sha256 else { return false }
            return data.count == size && Self.digest(data) == hash
        }
        // Legacy caches have no integrity record. Never accept an empty legacy file.
        return !data.isEmpty
    }

    private func writeList(_ name: String, data: Data) {
        write(data, to: name + ".txt")
    }

    private func saveMeta() {
        write(try? Self.encoder.encode(meta), to: "_meta.json")
    }

    private func write(_ data: Data?, to fileName: String) {
        guard let data else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: directory.appending(path: fileName), options: .atomic)
    }

    /// Deletes cached lists that no reference needs, directly or through includes.
    private func pruneUnused(keeping references: [SiteListReference]) {
        let needed = SiteListExpander.closure(of: references, files: files)
        for name in Array(files.keys) where !needed.contains(name) {
            files[name] = nil
            meta[name] = nil
            failedNames.remove(name)
            try? FileManager.default.removeItem(at: directory.appending(path: name + ".txt"))
        }
        failedNames.formIntersection(needed)
    }
}
