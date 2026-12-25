import Foundation

/// The last few versions of settings.json, taken before anything replaces it.
public struct SettingsBackups: Sendable {
    public struct Backup: Identifiable, Sendable, Equatable {
        public var id: URL {
            url
        }

        public let url: URL
        public let date: Date
    }

    public static let limit = 10
    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    public func list() -> [Backup] {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey]
        )) ?? []
        return urls.filter { $0.pathExtension == "json" }.compactMap { url in
            let date = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            return date.map { Backup(url: url, date: $0) }
        }
        .sorted { $0.date > $1.date }
    }

    @discardableResult
    public func create(from settings: AppSettings, at date: Date = Date()) -> URL? {
        let stamp = date.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: true))
        let url = directory.appending(path: "settings-\(stamp.replacing(":", with: "-")).json")
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try SettingsFile(url: url).save(settings)
            prune()
            return url
        } catch {
            return nil
        }
    }

    /// Keeps the bytes of a settings.json that could not be read, once per content. The name does not end in
    /// `.json`, so the copy is neither offered for restoring nor pushed out by ordinary backups.
    @discardableResult
    public func keepBroken(_ data: Data, at date: Date = Date()) -> URL? {
        guard !data.isEmpty else { return nil }
        let copies = brokenCopies()
        if let same = copies.first(where: { (try? Data(contentsOf: $0)) == data }) {
            return same
        }
        let stamp = date.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: true))
        let url = directory.appending(path: "settings.json.broken-\(stamp.replacing(":", with: "-"))")
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
        } catch {
            return nil
        }
        for old in brokenCopies().dropFirst(Self.limit) {
            try? FileManager.default.removeItem(at: old)
        }
        return url
    }

    /// Newest first: the time stamps in the names sort.
    public func brokenCopies() -> [URL] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return urls.filter { $0.lastPathComponent.hasPrefix("settings.json.broken-") }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    public func load(_ backup: Backup) -> AppSettings? {
        try? SettingsFile(url: backup.url).load()
    }

    /// The bytes of the last settings.json that read well. The name does not end in `.json`, so it is not listed
    /// among the backups and never pushed out by them.
    private var lastWorkingURL: URL {
        directory.appending(path: "settings.json.last-working")
    }

    func keepWorking(_ data: Data) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: lastWorkingURL, options: .atomic)
    }

    /// What to go back to when settings.json is damaged: the last one that read well, or else the newest backup
    /// that still reads.
    public func newestWorking() -> AppSettings? {
        if let settings = try? SettingsFile(url: lastWorkingURL).load() {
            return settings
        }
        return list().lazy.compactMap(load).first
    }

    private func prune() {
        for backup in list().dropFirst(Self.limit) {
            try? FileManager.default.removeItem(at: backup.url)
        }
    }
}
