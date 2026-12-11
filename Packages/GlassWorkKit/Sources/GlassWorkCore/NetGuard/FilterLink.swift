import Foundation
import NetGuardCore
import Observation
import os

/// XPC client of the filter extension.
///
/// On every (re)connect it sends a heartbeat (which makes the extension promote this connection), then the
/// latest snapshot. Heartbeats follow every 10 s. If the extension refuses a snapshot, or the connection is
/// interrupted or invalidated, the connection is dropped and a new one is made after a backoff of
/// 1 s, 2 s, 4 s … up to 30 s. A new connection always gets a newer accept sequence in the extension.
@MainActor @Observable
final class FilterLink: SnapshotSink {
    @ObservationIgnored private let names: XPCNames

    init(names: XPCNames) {
        self.names = names
    }

    enum Status: Equatable { case connected, disconnected }

    static let heartbeatInterval: Duration = .seconds(10)
    static let maxBackoff = 30

    private(set) var status: Status = .disconnected

    /// Answers the extension's `AppControl.checkNow`; returns true when a check result was produced.
    @ObservationIgnored var checkNowHandler: @MainActor () async -> Bool = { false }

    @ObservationIgnored private let log = Logger(subsystem: "io.github.evgenybaulin.GlassWork", category: "netguard")
    @ObservationIgnored private var connection: NSXPCConnection?
    /// Identifies the current connection; callbacks for an older one are ignored.
    @ObservationIgnored private var connectionID = 0
    @ObservationIgnored private var latest: GuardSnapshot?
    @ObservationIgnored private var running = false
    @ObservationIgnored private var failures = 0
    @ObservationIgnored private var heartbeatTask: Task<Void, Never>?
    @ObservationIgnored private var reconnectTask: Task<Void, Never>?

    func start() {
        guard !running else { return }
        running = true
        connect()
    }

    func stop() {
        running = false
        reconnectTask?.cancel()
        reconnectTask = nil
        tearDown()
    }

    // MARK: SnapshotSink

    func send(_ snapshot: GuardSnapshot) async {
        latest = snapshot
        guard connection != nil else { return }
        apply(snapshot, on: connectionID)
    }

    // MARK: Connection lifecycle

    private func connect() {
        guard running, connection == nil else { return }
        connectionID += 1
        let id = connectionID
        let newConnection = NSXPCConnection(machServiceName: names.machService, options: [.privileged])
        newConnection.setCodeSigningRequirement(names.filterRequirement)
        newConnection.remoteObjectInterface = NSXPCInterface(with: FilterControl.self)
        newConnection.exportedInterface = NSXPCInterface(with: AppControl.self)
        newConnection.exportedObject = AppControlEndpoint { [weak self] in
            guard let self else { return false }
            return await checkNowHandler()
        }
        newConnection.interruptionHandler = { @Sendable [weak self] in
            Task { @MainActor in self?.connectionLost(id, why: "interrupted") }
        }
        newConnection.invalidationHandler = { @Sendable [weak self] in
            Task { @MainActor in self?.connectionLost(id, why: "invalidated") }
        }
        connection = newConnection
        newConnection.resume()
        let attempt = failures + 1
        log.info("xpc: connecting (attempt \(attempt, privacy: .public))")

        // Heartbeat first: it authenticates us and makes this the extension's current connection.
        proxy(for: id)?.heartbeat()
        proxy(for: id)?.ping { @Sendable [weak self] _ in
            Task { @MainActor in self?.pingReplied(connection: id) }
        }
        if let latest {
            apply(latest, on: id)
        }
        startHeartbeats(for: id)
    }

    private func proxy(for id: Int) -> FilterControl? {
        guard id == connectionID, let connection else { return nil }
        return connection.remoteObjectProxyWithErrorHandler { @Sendable [weak self] _ in
            Task { @MainActor in self?.connectionLost(id, why: "message failed") }
        } as? FilterControl
    }

    private func apply(_ snapshot: GuardSnapshot, on id: Int) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        let revision = snapshot.revision
        proxy(for: id)?.apply(snapshot: data) { @Sendable [weak self] accepted in
            Task { @MainActor in self?.applyReplied(accepted, revision: revision, connection: id) }
        }
    }

    private func applyReplied(_ accepted: Bool, revision: Int, connection id: Int) {
        guard id == connectionID else { return }
        if accepted {
            markConnected(id, resetBackoff: true)
        } else {
            // The extension considers this connection superseded; a new one gets a newer sequence.
            log.error("xpc: snapshot revision \(revision, privacy: .public) refused, reconnecting")
            connectionLost(id, why: "snapshot refused")
        }
    }

    /// A ping reply proves the link works but not that the extension takes our snapshots (schema skew
    /// during an update): the backoff is reset only by an accepted apply, or here when there is
    /// nothing to send yet.
    private func pingReplied(connection id: Int) {
        markConnected(id, resetBackoff: latest == nil)
    }

    private func markConnected(_ id: Int, resetBackoff: Bool) {
        guard id == connectionID, connection != nil else { return }
        if resetBackoff {
            failures = 0
        }
        if status != .connected {
            status = .connected
            log.info("xpc: connected")
        }
    }

    private func connectionLost(_ id: Int, why: String) {
        guard id == connectionID, connection != nil else { return }
        log.info("xpc: connection \(why, privacy: .public)")
        tearDown()
        scheduleReconnect()
    }

    private func tearDown() {
        heartbeatTask?.cancel()
        heartbeatTask = nil
        let old = connection
        connection = nil
        connectionID += 1 // late callbacks of the old connection are ignored
        old?.invalidate()
        status = .disconnected
    }

    private func scheduleReconnect() {
        guard running else { return }
        let delay = min(Self.maxBackoff, 1 << min(failures, 5))
        failures += 1
        reconnectTask?.cancel()
        reconnectTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self else { return }
            reconnectTask = nil
            connect()
        }
    }

    private func startHeartbeats(for id: Int) {
        heartbeatTask?.cancel()
        heartbeatTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.heartbeatInterval)
                guard !Task.isCancelled, let self, id == connectionID else { return }
                proxy(for: id)?.heartbeat()
            }
        }
    }
}

/// Object exported to the extension. Called on an XPC queue, so it is nonisolated; it hops to the
/// main actor to run the check and replies once the check has finished.
private final class AppControlEndpoint: NSObject, AppControl, Sendable {
    private let handler: @MainActor @Sendable () async -> Bool

    init(handler: @escaping @MainActor @Sendable () async -> Bool) {
        self.handler = handler
    }

    func checkNow(reply: @escaping (Bool) -> Void) {
        let reply = UncheckedReply(reply)
        let handler = handler
        Task { @MainActor in
            let produced = await handler()
            reply.call(produced)
        }
    }
}

// @unchecked: XPC reply blocks may be called from any thread exactly once; they are not annotated `Sendable`.
private struct UncheckedReply: @unchecked Sendable {
    private let block: (Bool) -> Void
    init(_ block: @escaping (Bool) -> Void) {
        self.block = block
    }

    func call(_ value: Bool) {
        block(value)
    }
}
