import Foundation

public protocol UpdateHTTPReading: Sendable {
    func get(_ url: URL, timeout: TimeInterval) async throws -> Data
}

/// No persistent cache or cookies; a check cannot downgrade an HTTPS feed via a redirect.
public struct UpdateHTTPClient: UpdateHTTPReading {
    public init() {}

    public func get(_ url: URL, timeout: TimeInterval) async throws -> Data {
        guard Self.isHTTPS(url) else { throw UpdateError.insecureURL }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout
        configuration.httpCookieStorage = nil
        let session = URLSession(configuration: configuration, delegate: HTTPSRedirects(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.setValue("GlassWork-Updates", forHTTPHeaderField: "User-Agent")
        request.setValue("application/json, application/xml, text/xml", forHTTPHeaderField: "Accept")
        let (bytes, response) = try await session.bytes(for: request)
        guard let response = response as? HTTPURLResponse else { throw UpdateError.invalidOutput("HTTP") }
        guard (200 ..< 300).contains(response.statusCode) else { throw UpdateError.httpStatus(response.statusCode) }
        let limit = 4 * 1024 * 1024
        guard response.expectedContentLength <= limit else { throw UpdateError.responseTooLarge }
        var data = Data()
        for try await byte in bytes {
            guard data.count < limit else { throw UpdateError.responseTooLarge }
            data.append(byte)
        }
        return data
    }

    public static func isHTTPS(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https" && url.host != nil && url.user == nil && url.password == nil
    }
}

private final class HTTPSRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _: URLSession,
        task _: URLSessionTask,
        willPerformHTTPRedirection _: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(request.url.map(UpdateHTTPClient.isHTTPS) == true ? request : nil)
    }
}

public struct UpdateCommandReader: Sendable {
    public let runner: any ProcessRunning
    public let resolve: @Sendable (String) -> String?
    public let timeout: TimeInterval

    public init(
        runner: any ProcessRunning = ProcessRunner(environment: UpdateCommandReader.toolEnvironment()),
        timeout: TimeInterval = 20,
        resolve: @escaping @Sendable (String) -> String? = UpdateCommandReader.executable
    ) {
        self.runner = runner
        self.timeout = timeout
        self.resolve = resolve
    }

    public static func executable(_ name: String) -> String? {
        if name.hasPrefix("/") { return FileManager.default.isExecutableFile(atPath: name) ? name : nil }
        return searchDirectories.map { "\($0)/\(name)" }
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// Scripts using '/usr/bin/env node' need the same search paths as executable discovery in a GUI process.
    public static func toolEnvironment() -> [String: String] {
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = searchDirectories.joined(separator: ":")
        return environment
    }

    private static var searchDirectories: [String] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let inherited = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map(String.init)
        let defaults = [
            "/opt/homebrew/bin", "/usr/local/bin", "\(home)/.local/bin", "\(home)/.cargo/bin",
            "\(home)/.npm-global/bin", "\(home)/.bun/bin", "/usr/bin", "/usr/sbin", "/bin", "/sbin",
        ]
        var seen: Set<String> = []
        return (inherited + defaults).filter { $0.hasPrefix("/") && seen.insert($0).inserted }
    }

    /// A vanished executable is equivalent to an optional tool that was never installed.
    public func read(
        _ name: String,
        _ arguments: [String],
        accepting statuses: Set<Int32> = [0]
    ) async throws -> String? {
        try Task.checkCancellation()
        guard let path = resolve(name) else { return nil }
        do {
            let result = try await runner.run(path, arguments: arguments, timeout: timeout)
            guard statuses.contains(result.status) else { throw UpdateError.commandFailed(name, result.status) }
            return result.stdout
        } catch ProcessRunnerError.notFound {
            return nil
        }
    }
}

public struct InstalledUpdateApp: Sendable, Equatable {
    public let url: URL
    public let bundleID: String
    public let name: String
    public let version: String
    public let build: String
    public let isAppStore: Bool
    public let isHomebrew: Bool
    public let feedURL: URL?

    public init(
        url: URL, bundleID: String, name: String, version: String, build: String = "",
        isAppStore: Bool = false, isHomebrew: Bool = false, feedURL: URL? = nil
    ) {
        self.url = url
        self.bundleID = bundleID
        self.name = name
        self.version = version
        self.build = build
        self.isAppStore = isAppStore
        self.isHomebrew = isHomebrew
        self.feedURL = feedURL
    }

    public static func parse(
        plist: Data, url: URL, isAppStore: Bool, isHomebrew: Bool
    ) throws -> InstalledUpdateApp? {
        let object = try PropertyListSerialization.propertyList(from: plist, format: nil)
        guard let values = object as? [String: Any], let bundleID = values["CFBundleIdentifier"] as? String,
              let version = (values["CFBundleShortVersionString"] ?? values["CFBundleVersion"]) as? String
        else { return nil }
        return InstalledUpdateApp(
            url: url, bundleID: bundleID,
            name: values["CFBundleDisplayName"] as? String ?? values["CFBundleName"] as? String
                ?? url.deletingPathExtension().lastPathComponent,
            version: version, build: values["CFBundleVersion"] as? String ?? version,
            isAppStore: isAppStore, isHomebrew: isHomebrew,
            feedURL: (values["SUFeedURL"] as? String).flatMap(URL.init(string:))
        )
    }
}

public protocol UpdateAppReading: Sendable {
    func apps() -> [InstalledUpdateApp]
}

public struct UpdateAppCatalog: UpdateAppReading {
    public let directories: [URL]
    public let caskDirectories: [URL]

    public init(directories: [URL]? = nil, caskDirectories: [URL]? = nil) {
        self.directories = directories ?? [
            URL(filePath: "/Applications"),
            FileManager.default.homeDirectoryForCurrentUser.appending(path: "Applications"),
        ]
        self.caskDirectories = caskDirectories ?? [
            URL(filePath: "/opt/homebrew/Caskroom"), URL(filePath: "/usr/local/Caskroom"),
        ]
    }

    public func apps() -> [InstalledUpdateApp] {
        let managed = Set(caskDirectories.flatMap(appURLs).map { $0.resolvingSymlinksInPath().path })
        var seen: Set<String> = []
        return directories.flatMap(appURLs).compactMap { url in
            let path = url.resolvingSymlinksInPath().path
            guard seen.insert(path).inserted,
                  let data = try? Data(contentsOf: url.appending(path: "Contents/Info.plist"))
            else { return nil }
            return try? InstalledUpdateApp.parse(
                plist: data, url: url,
                isAppStore: FileManager.default.fileExists(atPath: url.appending(path: "Contents/_MASReceipt").path),
                isHomebrew: managed.contains(path)
            )
        }
    }

    private func appURLs(in directory: URL) -> [URL] {
        guard let enumerator = FileManager.default.enumerator(
            at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
        ) else { return [] }
        var apps: [URL] = []
        for case let url as URL in enumerator {
            if url.pathExtension == "app" {
                apps.append(url)
                enumerator.skipDescendants()
            } else if enumerator.level >= 4 {
                enumerator.skipDescendants()
            }
        }
        return apps.sorted { $0.path < $1.path }
    }
}
