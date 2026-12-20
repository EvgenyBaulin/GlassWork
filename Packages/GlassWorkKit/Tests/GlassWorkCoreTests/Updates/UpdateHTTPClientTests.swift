import Foundation
@testable import GlassWorkCore
import Testing

/// URLProtocol owns its callback lifecycle; this subclass has no mutable stored state.
private final class UpdateFixtureProtocol: URLProtocol, @unchecked Sendable {
    override static func canInit(with request: URLRequest) -> Bool { request.url?.host == "updates.invalid" }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else { return }
        let name = url.lastPathComponent
        if name == "waiting" { return }
        let count = switch name {
        case "limit", "declared", "overflow": UpdateHTTPClient.responseLimit
        default: 128 * 1024
        }
        let headers = name == "declared" ? ["Content-Length": "\(count + 1)"] : [:]
        guard let response = HTTPURLResponse(
            url: url, statusCode: name == "unavailable" ? 503 : 200, httpVersion: "HTTP/1.1", headerFields: headers
        ) else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        let chunk = Data(repeating: 0x61, count: 16 * 1024)
        for _ in 0 ..< count / chunk.count { client?.urlProtocol(self, didLoad: chunk) }
        if name == "overflow" { client?.urlProtocol(self, didLoad: Data([0x62])) }
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

struct UpdateHTTPClientTests {
    private func session() -> URLSession {
        let configuration = UpdateHTTPClient.configuration()
        configuration.protocolClasses = [UpdateFixtureProtocol.self]
        return URLSession(configuration: configuration)
    }

    private func url(_ path: String) -> URL { URL(string: "https://updates.invalid/\(path)")! }

    @Test func chunksAreCombinedAndSessionSurvivesMultipleRequests() async throws {
        let session = session()
        defer { session.invalidateAndCancel() }
        let client = UpdateHTTPClient(session: session)
        for _ in 0 ..< 2 {
            let data = try await client.get(url("small"), timeout: 1)
            #expect(data == Data(repeating: 0x61, count: 128 * 1024))
            #expect(client.session === session)
        }
    }

    @Test func acceptsExactlyFourMegabytes() async throws {
        let session = session()
        defer { session.invalidateAndCancel() }
        let data = try await UpdateHTTPClient(session: session).get(url("limit"), timeout: 1)
        #expect(data.count == UpdateHTTPClient.responseLimit)
    }

    @Test(arguments: ["declared", "overflow"])
    func rejectsOversizeDeclaredAndUnknownLengthResponses(path: String) async {
        let session = session()
        defer { session.invalidateAndCancel() }
        await #expect(throws: UpdateError.responseTooLarge) {
            try await UpdateHTTPClient(session: session).get(url(path), timeout: 1)
        }
    }

    @Test func HTTPErrorDoesNotPoisonSession() async throws {
        let session = session()
        defer { session.invalidateAndCancel() }
        let client = UpdateHTTPClient(session: session)
        await #expect(throws: UpdateError.httpStatus(503)) { try await client.get(url("unavailable"), timeout: 1) }
        #expect(try await client.get(url("small"), timeout: 1).count == 128 * 1024)
    }

    @Test func cancellationDoesNotPoisonSession() async throws {
        let session = session()
        defer { session.invalidateAndCancel() }
        let client = UpdateHTTPClient(session: session)
        // A long timeout, so only the cancellation can end the request even on a busy machine.
        let request = Task { try await client.get(url("waiting"), timeout: 30) }
        await Task.yield()
        request.cancel()
        await #expect(throws: CancellationError.self) { try await request.value }
        #expect(try await client.get(url("small"), timeout: 1).count == 128 * 1024)
    }
}
