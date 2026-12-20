import Foundation
import NetGuardCore
import Network

/// Probes a local proxy with a TCP connect once a second and reports when it goes down or comes back.
actor ProxyWatcher {
    private let endpoint: ProxyEndpoint
    private let interval: Duration
    private let timeout: Duration

    /// While the proxy answers there is little to hurry for; once it fails, look again quickly.
    private let healthyInterval: Duration

    init(
        endpoint: ProxyEndpoint,
        interval: Duration = .seconds(1),
        healthyInterval: Duration = .seconds(3),
        timeout: Duration = .milliseconds(500)
    ) {
        self.endpoint = endpoint
        self.interval = interval
        self.healthyInterval = healthyInterval
        self.timeout = timeout
    }

    /// The wait before the next probe, and how far the system may move it.
    static func wait(
        afterReachable reachable: Bool, healthy: Duration, fast: Duration
    ) -> (interval: Duration, tolerance: Duration) {
        let interval = reachable ? healthy : fast
        return (interval, interval / 5)
    }

    func events() -> AsyncStream<ProxyEvent> {
        let endpoint = endpoint, interval = interval, timeout = timeout, healthyInterval = healthyInterval
        return AsyncStream { continuation in
            let task = Task {
                var health = ProxyHealth()
                while !Task.isCancelled {
                    let reachable = await Self.probe(endpoint: endpoint, timeout: timeout)
                    if Task.isCancelled {
                        break
                    }
                    if let event = health.record(success: reachable) {
                        continuation.yield(event)
                    }
                    let wait = Self.wait(afterReachable: reachable, healthy: healthyInterval, fast: interval)
                    try? await Task.sleep(for: wait.interval, tolerance: wait.tolerance)
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    // @unchecked: `done` is guarded by `lock`; the other properties are immutable.
    /// Finishes a probe exactly once, whichever of the connection state and the timeout comes first.
    private final class ProbeState: @unchecked Sendable {
        private let lock = NSLock()
        private var done = false
        let connection: NWConnection
        let continuation: CheckedContinuation<Bool, Never>

        init(connection: NWConnection, continuation: CheckedContinuation<Bool, Never>) {
            self.connection = connection
            self.continuation = continuation
        }

        func finish(_ result: Bool) {
            let first = lock.withLock {
                defer { done = true }
                return !done
            }
            guard first else { return }
            connection.stateUpdateHandler = nil
            connection.cancel()
            continuation.resume(returning: result)
        }
    }

    static func probe(endpoint: ProxyEndpoint, timeout: Duration) async -> Bool {
        guard (1 ... 65535).contains(endpoint.port),
              let port = NWEndpoint.Port(rawValue: UInt16(endpoint.port)) else { return false }
        let connection = NWConnection(host: NWEndpoint.Host(endpoint.host), port: port, using: .tcp)
        let queue = DispatchQueue(label: "io.github.evgenybaulin.GlassWork.netguard.proxyprobe")
        let seconds = Double(timeout.components.seconds) + Double(timeout.components.attoseconds) / 1e18
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                let state = ProbeState(connection: connection, continuation: continuation)
                connection.stateUpdateHandler = { newState in
                    switch newState {
                    case .ready: state.finish(true)
                    case .failed, .cancelled: state.finish(false)
                    default: break
                    }
                }
                connection.start(queue: queue)
                queue.asyncAfter(deadline: .now() + seconds) { state.finish(false) }
            }
        } onCancel: {
            connection.cancel()
        }
    }
}
