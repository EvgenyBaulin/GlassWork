import Foundation

public protocol HTTPFetching: Sendable {
    func get(_ url: URL, timeout: Duration) async throws -> (body: Data, status: Int)
    /// A GET with extra request headers (`If-None-Match`, `If-Modified-Since`) that also returns the
    /// validators of the answer. The default sends no headers and returns no validators.
    func get(_ url: URL, headers: [String: String], timeout: Duration) async throws -> HTTPReply
}

public struct HTTPReply: Equatable, Sendable {
    public var body: Data
    public var status: Int
    public var etag: String?
    public var lastModified: String?

    public init(body: Data, status: Int, etag: String? = nil, lastModified: String? = nil) {
        self.body = body
        self.status = status
        self.etag = etag
        self.lastModified = lastModified
    }
}

public extension HTTPFetching {
    func get(_ url: URL, headers _: [String: String], timeout: Duration) async throws -> HTTPReply {
        let (body, status) = try await get(url, timeout: timeout)
        return HTTPReply(body: body, status: status)
    }
}

/// Each request runs in its own ephemeral session, invalidated afterwards, so a check never rides a
/// connection opened on an earlier network path.
public struct URLSessionFetcher: HTTPFetching {
    public init() {}

    private static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        return URLSession(configuration: configuration)
    }

    public func get(_ url: URL, timeout: Duration) async throws -> (body: Data, status: Int) {
        let reply = try await get(url, headers: [:], timeout: timeout)
        return (reply.body, reply.status)
    }

    public func get(_ url: URL, headers: [String: String], timeout: Duration) async throws -> HTTPReply {
        var req = URLRequest(url: url)
        req.timeoutInterval = Double(timeout.components.seconds) + Double(timeout.components.attoseconds) / 1e18
        for (name, value) in headers {
            req.setValue(value, forHTTPHeaderField: name)
        }
        let session = Self.makeSession()
        defer { session.invalidateAndCancel() }
        let (data, resp) = try await session.data(for: req)
        let http = resp as? HTTPURLResponse
        return HTTPReply(
            body: data,
            status: http?.statusCode ?? 0,
            etag: http?.value(forHTTPHeaderField: "ETag"),
            lastModified: http?.value(forHTTPHeaderField: "Last-Modified")
        )
    }
}
