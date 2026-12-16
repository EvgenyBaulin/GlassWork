import Foundation
import Network
import Synchronization

public enum IPFamily: String, Equatable, Sendable { case ipv4, ipv6 }

/// HTTPS GET over a fresh connection restricted to one IP family, ignoring system proxies, so the check
/// sees the address each family actually leaves from. One connection per request, closed afterwards.
public struct FamilyFetcher: Sendable {
    public let family: IPFamily

    public init(family: IPFamily) {
        self.family = family
    }

    public func get(_ url: URL, timeout: Duration) async throws -> (body: Data, status: Int) {
        guard url.scheme?.lowercased() == "https", let host = url.host(), !host.isEmpty else {
            throw URLError(.unsupportedURL)
        }
        let port = NWEndpoint.Port(rawValue: UInt16(url.port ?? 443)) ?? .https
        let parameters = NWParameters(tls: NWProtocolTLS.Options(), tcp: NWProtocolTCP.Options())
        parameters.preferNoProxies = true
        if let ipOptions = parameters.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options {
            ipOptions.version = family == .ipv4 ? .v4 : .v6
        }
        let connection = NWConnection(host: NWEndpoint.Host(host), port: port, using: parameters)
        var path = url.path(percentEncoded: true)
        if path.isEmpty {
            path = "/"
        }
        if let query = url.query(percentEncoded: true) {
            path += "?" + query
        }
        let request = "GET \(path) HTTP/1.1\r\nHost: \(host)\r\nUser-Agent: GlassWork\r\nAccept: */*\r\n"
            + "Accept-Encoding: identity\r\nConnection: close\r\n\r\n"
        let exchange = Exchange(connection: connection, request: Data(request.utf8))
        do {
            return try await withTaskCancellationHandler {
                try await withThrowingTaskGroup(of: (body: Data, status: Int).self) { group in
                    group.addTask { try await exchange.run() }
                    group.addTask {
                        try await Task.sleep(for: timeout)
                        throw URLError(.timedOut)
                    }
                    defer {
                        group.cancelAll()
                        exchange.cancel()
                    }
                    guard let first = try await group.next() else { throw URLError(.unknown) }
                    return first
                }
            } onCancel: {
                exchange.cancel()
            }
        } catch {
            // Never ready: no route, refused, or nothing answered in time on this family. A TLS failure
            // means the connection itself was made, so it is not "no connection".
            if case NWError.tls = error {
                throw error
            }
            if !Task.isCancelled, !exchange.connected {
                throw GeoNoConnection()
            }
            throw error
        }
    }
}

/// One request/response on one connection. Callbacks arrive on a private serial queue; the continuation
/// is resumed exactly once (guarded by `finished`, only touched on that queue).
private final class Exchange: @unchecked Sendable {
    // @unchecked: `buffer`, `finished` and `continuation` are only touched on `queue`; `ready` is a Mutex.
    private let ready = Mutex(false)
    private let connection: NWConnection
    private let request: Data
    private let queue = DispatchQueue(label: "io.github.evgenybaulin.GlassWork.netguard.fetch")
    private var buffer = Data()
    private var finished = false
    private var continuation: CheckedContinuation<(body: Data, status: Int), any Error>?

    init(connection: NWConnection, request: Data) {
        self.connection = connection
        self.request = request
    }

    func run() async throws -> (body: Data, status: Int) {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                guard !self.finished else {
                    continuation.resume(throwing: CancellationError())
                    return
                }
                self.continuation = continuation
                self.connection.stateUpdateHandler = { [weak self] state in self?.stateChanged(state) }
                self.connection.start(queue: self.queue)
            }
        }
    }

    func cancel() {
        queue.async { self.finish(.failure(CancellationError())) }
    }

    /// The connection became ready at some point.
    var connected: Bool {
        ready.withLock { $0 }
    }

    private func stateChanged(_ state: NWConnection.State) {
        switch state {
        case .ready:
            ready.withLock { $0 = true }
            connection.send(content: request, completion: .contentProcessed { [weak self] error in
                if let error {
                    self?.finish(.failure(error))
                } else {
                    self?.receive()
                }
            })
        case let .failed(error), let .waiting(error):
            finish(.failure(error))
        case .cancelled:
            finish(.failure(CancellationError()))
        default:
            break
        }
    }

    private func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if let data {
                buffer.append(data)
            }
            switch HTTPResponseParser.parse(buffer, closed: isComplete || error != nil) {
            case let .complete(status, body):
                finish(.success((body, status)))
            case .invalid:
                finish(.failure(error ?? URLError(.badServerResponse)))
            case .incomplete:
                receive()
            }
        }
    }

    private func finish(_ result: Result<(body: Data, status: Int), any Error>) {
        guard !finished else { return }
        finished = true
        connection.stateUpdateHandler = nil
        connection.cancel()
        continuation?.resume(with: result)
        continuation = nil
    }
}
