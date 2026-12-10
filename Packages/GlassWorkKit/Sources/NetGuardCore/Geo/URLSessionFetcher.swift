import Foundation

public protocol HTTPFetching: Sendable {
    func get(_ url: URL, timeout: Duration) async throws -> (body: Data, status: Int)
}

public struct URLSessionFetcher: HTTPFetching {
    private let session: URLSession

    public init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        session = URLSession(configuration: configuration)
    }

    public func get(_ url: URL, timeout: Duration) async throws -> (body: Data, status: Int) {
        var req = URLRequest(url: url)
        req.timeoutInterval = Double(timeout.components.seconds) + Double(timeout.components.attoseconds) / 1e18
        let (data, resp) = try await session.data(for: req)
        return (data, (resp as? HTTPURLResponse)?.statusCode ?? 0)
    }
}
