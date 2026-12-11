import Foundation
import NetGuardCore
import os

// @unchecked: connection bookkeeping is inside `connectionLock`; the other properties are immutable.
/// Mach-service XPC endpoint for the app. Exports `FilterControl`, imports `AppControl`.
final class XPCListener: NSObject, NSXPCListenerDelegate, FilterControl, @unchecked Sendable {
    private let state: FilterState
    /// Called after a snapshot is adopted, with the paused flows to resume.
    private let onApply: ([FilterState.Resume]) -> Void
    private let listener: NSXPCListener
    private let log = Logger(subsystem: "io.github.evgenybaulin.GlassWork.filter", category: "filter")

    /// Accepted connections, each with a monotonically increasing accept sequence number (from 1).
    /// Entries are keyed by `ObjectIdentifier` and removed in the invalidation handler; a connection is
    /// alive while it delivers a message, so an identifier cannot be a reused one at lookup time.
    private struct Connections {
        var nextSequence: UInt64 = 1
        var sequences: [ObjectIdentifier: UInt64] = [:]
        var current: NSXPCConnection?
        /// Sequence of the newest authenticated connection. Not reset when it goes away, so an older
        /// connection can never become current again.
        var currentSequence: UInt64 = 0
    }

    private let connectionLock = OSAllocatedUnfairLock<Connections>(uncheckedState: Connections())

    private let names: XPCNames

    init(state: FilterState, names: XPCNames, onApply: @escaping ([FilterState.Resume]) -> Void) {
        self.state = state
        self.names = names
        self.onApply = onApply
        listener = NSXPCListener(machServiceName: names.machService)
        super.init()
        listener.delegate = self
    }

    func start() {
        listener.resume()
        log.info("xpc: listening")
    }

    func invalidate() {
        listener.invalidate()
        // Swap out under the lock, call XPC after releasing it.
        let old = connectionLock
            .withLockUnchecked { connections -> NSXPCConnection? in
                defer { connections.current = nil }; return connections.current
            }
        old?.invalidate()
    }

    // MARK: NSXPCListenerDelegate

    func listener(_: NSXPCListener, shouldAcceptNewConnection newConnection: NSXPCConnection) -> Bool {
        // Messages from a client that does not satisfy the requirement are rejected by XPC itself.
        newConnection.setCodeSigningRequirement(names.appRequirement)
        newConnection.exportedInterface = NSXPCInterface(with: FilterControl.self)
        newConnection.exportedObject = self
        newConnection.remoteObjectInterface = NSXPCInterface(with: AppControl.self)
        // Compared by identity: a weak reference may already be nil here.
        let id = ObjectIdentifier(newConnection)
        connectionLock.withLockUnchecked { connections in
            connections.sequences[id] = connections.nextSequence
            connections.nextSequence += 1
        }
        newConnection.invalidationHandler = { [weak self] in
            // appLastSeen is intentionally kept; the 30 s app-absent rule handles absence.
            self?.connectionLock.withLockUnchecked { connections in
                connections.sequences.removeValue(forKey: id)
                if let cur = connections.current, ObjectIdentifier(cur) == id {
                    connections.current = nil
                }
            }
        }
        // Not promoted to `current` here: the code-signing requirement only gates messages the peer
        // sends, so an unauthenticated process could otherwise connect silently, evict the app's
        // connection and receive checkNow. Promotion happens in `authorizeSender()`.
        newConnection.resume()
        return true
    }

    /// Called from inside authenticated messages (apply, heartbeat, ping): XPC has already checked the
    /// sender against the code-signing requirement. Returns the sender's accept sequence, or nil when the
    /// sender is older than the current connection (a delayed message from a superseded app process).
    /// A newer sender becomes `current`; the previous connection is invalidated after the lock is released.
    private func authorizeSender() -> UInt64? {
        guard let sender = NSXPCConnection.current() else { return nil }
        let id = ObjectIdentifier(sender)
        let result: (sequence: UInt64?, old: NSXPCConnection?) = connectionLock.withLockUnchecked { connections in
            guard let seq = connections.sequences[id], seq >= connections.currentSequence else { return (nil, nil) }
            if seq == connections.currentSequence {
                return (seq, nil)
            }
            let old = connections.current
            connections.current = sender
            connections.currentSequence = seq
            return (seq, old)
        }
        if let old = result.old, old !== sender {
            old.invalidate()
        }
        if result.sequence == nil {
            log.info("xpc: message from superseded connection ignored")
        }
        return result.sequence
    }

    // MARK: Outbound

    /// Asks the connected app for a fresh country check. No-op if no app is connected.
    func requestCheckNow() {
        guard let connection = connectionLock.withLockUnchecked({ $0.current }) else { return }
        let proxy = connection.remoteObjectProxyWithErrorHandler { [log] _ in
            log.error("xpc: checkNow failed")
        } as? AppControl
        proxy?.checkNow { _ in }
    }

    // MARK: FilterControl

    func apply(snapshot: Data, reply: @escaping (Bool) -> Void) {
        guard let sequence = authorizeSender(), let resumes = state.apply(snapshot, connection: sequence) else {
            reply(false)
            return
        }
        onApply(resumes)
        reply(true)
    }

    func ping(reply: @escaping (String) -> Void) {
        // A superseded connection gets a reply (so its reply block is not left dangling) but no promotion.
        guard authorizeSender() != nil else {
            reply("NetGuardFilter superseded connection")
            return
        }
        reply("NetGuardFilter revision \(state.revision)")
    }

    func stats(reply: @escaping (Int, Int) -> Void) {
        let counts = state.stats
        reply(counts.allowed, counts.dropped)
    }

    func heartbeat() {
        guard authorizeSender() != nil else { return }
        state.heartbeat()
    }
}
