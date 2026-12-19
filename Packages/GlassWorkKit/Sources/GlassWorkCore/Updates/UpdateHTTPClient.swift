import Foundation
import Synchronization

/// One ephemeral session for update traffic, with bounded delegate-delivered chunks.
public struct UpdateHTTPClient: UpdateHTTPReading {
    static let responseLimit = 4 * 1024 * 1024
    static let sharedSession = URLSession(configuration: configuration())
    let session: URLSession

    public init() { session = Self.sharedSession }

    init(session: URLSession) { self.session = session }

    static func configuration() -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpMaximumConnectionsPerHost = 2
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.timeoutIntervalForResource = 60
        return configuration
    }

    public func get(_ url: URL, timeout: TimeInterval) async throws -> Data {
        guard Self.isHTTPS(url) else { throw UpdateError.insecureURL }
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.setValue("GlassWork-Updates", forHTTPHeaderField: "User-Agent")
        request.setValue("application/json, application/xml, text/xml", forHTTPHeaderField: "Accept")
        let response = UpdateHTTPResponse()
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                let task = session.dataTask(with: request)
                task.delegate = response
                response.start(task, continuation: continuation)
            }
        } onCancel: {
            response.cancel()
        }
    }

    public static func isHTTPS(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https" && url.host != nil && url.user == nil && url.password == nil
    }
}

private final class UpdateHTTPResponse: NSObject, URLSessionDataDelegate {
    private struct State {
        var data = Data()
        var continuation: CheckedContinuation<Data, any Error>?
        var task: URLSessionDataTask?
        var cancelled = false
    }

    private let state = Mutex(State())

    func start(_ task: URLSessionDataTask, continuation: CheckedContinuation<Data, any Error>) {
        let cancelled = state.withLock { state in
            guard !state.cancelled else { return true }
            state.task = task
            state.continuation = continuation
            return false
        }
        if cancelled {
            task.cancel()
            continuation.resume(throwing: CancellationError())
        } else {
            task.resume()
        }
    }

    func cancel() {
        let task = state.withLock { state in
            state.cancelled = true
            return state.task
        }
        task?.cancel()
    }

    func urlSession(
        _: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        let error: UpdateError? = if let http = response as? HTTPURLResponse {
            if !(200 ..< 300).contains(http.statusCode) {
                .httpStatus(http.statusCode)
            } else if response.expectedContentLength > UpdateHTTPClient.responseLimit {
                .responseTooLarge
            } else {
                nil
            }
        } else {
            .invalidOutput("HTTP")
        }
        if let error {
            complete(error: error)
            completionHandler(.cancel)
            dataTask.cancel()
        } else {
            completionHandler(.allow)
        }
    }

    func urlSession(_: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        let tooLarge = state.withLock { state in
            guard state.continuation != nil else { return false }
            guard data.count <= UpdateHTTPClient.responseLimit - state.data.count else { return true }
            state.data.append(data)
            return false
        }
        if tooLarge {
            complete(error: UpdateError.responseTooLarge)
            dataTask.cancel()
        }
    }

    func urlSession(_: URLSession, task _: URLSessionTask, didCompleteWithError error: (any Error)?) {
        complete(error: error)
    }

    func urlSession(
        _: URLSession, task _: URLSessionTask, willPerformHTTPRedirection _: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(request.url.map(UpdateHTTPClient.isHTTPS) == true ? request : nil)
    }

    private func complete(error: (any Error)?) {
        let completion = state.withLock { state -> (CheckedContinuation<Data, any Error>, Result<Data, any Error>)? in
            guard let continuation = state.continuation else { return nil }
            let result: Result<Data, any Error> = if state.cancelled {
                .failure(CancellationError())
            } else if let error {
                .failure(error)
            } else {
                .success(state.data)
            }
            state.continuation = nil
            state.task = nil
            state.data = Data()
            return (continuation, result)
        }
        if let (continuation, result) = completion { continuation.resume(with: result) }
    }
}
