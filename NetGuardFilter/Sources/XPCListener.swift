import Foundation
import NetGuardCore
import os

// @unchecked: connection bookkeeping is inside `connectionLock`; the other properties are immutable.
/// Mach-service XPC endpoint for the app. Exports `FilterControl`, imports `AppControl`.
final class XPCListener: NSObject, NSXPCListenerDelegate, FilterControl, @unchecked Sendable {
    private let state: FilterState
    /// Carries out the effects of a state change (resume, drop flows).
    private let onEffects: (FilterState.Engine.Effects) -> Void
    private let listener: NSXPCListener
    private let version = FilterVersion.of(.main)
    private let log = Logger(subsystem: "io.github.evgenybaulin.GlassWork.filter", category: "filter")

    /// Accepted connections, each with a monotonically increasing accept sequence number (from 1).
    /// Entries are keyed by `ObjectIdentifier` and removed in the invalidation handler; a connection is
    /// alive while it delivers a message, so an identifier cannot be a reused one at lookup time.
    private struct Connections {
        var nextSequence: UInt64 = 1
        var sequences: [ObjectIdentifier: UInt64] = [:]
        var current: NSXPCConnection?
        var arbiter = ConnectionArbiter()
    }

    private let connectionLock = OSAllocatedUnfairLock<Connections>(uncheckedState: Connections())

    private let names: XPCNames

    init(state: FilterState, names: XPCNames, onEffects: @escaping (FilterState.Engine.Effects) -> Void) {
        self.state = state
        self.names = names
        self.onEffects = onEffects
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
        let sequence = connectionLock.withLockUnchecked { connections in
            defer { connections.nextSequence += 1 }
            connections.sequences[id] = connections.nextSequence
            return connections.nextSequence
        }
        newConnection.invalidationHandler = { [weak self] in
            // The app's absence is handled by the liveness rule; a quitting app says so first.
            self?.connectionLock.withLockUnchecked { connections in
                connections.sequences.removeValue(forKey: id)
                if let cur = connections.current, ObjectIdentifier(cur) == id {
                    connections.current = nil
                }
                connections.arbiter.gone(sequence: sequence)
            }
        }
        // Not promoted to `current` here: the code-signing requirement only gates messages the peer
        // sends, so an unauthenticated process could otherwise connect silently, evict the app's
        // connection and receive checkNow. Promotion happens in `authorizeSender()`.
        newConnection.resume()
        return true
    }

    /// Called from inside authenticated messages: XPC has already checked the sender against the
    /// code-signing requirement. Returns the sender's accept sequence, or nil when it may not speak for the
    /// app: older than the current connection, or newer while the current one is alive (a second instance).
    private func authorizeSender(now: Date = Date()) -> UInt64? {
        guard let sender = NSXPCConnection.current() else { return nil }
        let id = ObjectIdentifier(sender)
        let result: (sequence: UInt64?, old: NSXPCConnection?) = connectionLock.withLockUnchecked { connections in
            guard let seq = connections.sequences[id] else { return (nil, nil) }
            switch connections.arbiter.authorize(sequence: seq, now: now) {
            case .current:
                return (seq, nil)
            case .promote:
                let old = connections.current
                connections.current = sender
                return (seq, old)
            case .refuse:
                return (nil, nil)
            }
        }
        if let old = result.old, old !== sender {
            old.invalidate()
        }
        if result.sequence == nil {
            log.info("xpc: message from a connection that is not current ignored")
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
        guard let sequence = authorizeSender() else {
            reply(false)
            return
        }
        let (accepted, effects) = state.apply(snapshot, connection: sequence)
        onEffects(effects)
        reply(accepted)
    }

    func ping(reply: @escaping (String) -> Void) {
        // A refused connection gets a reply (so its reply block is not left dangling) but no promotion.
        guard authorizeSender() != nil else {
            reply("NetGuardFilter superseded connection")
            return
        }
        let pause = state.engine.pauseRecord
        let now = Date()
        reply(FilterVersion.pingReply(
            revision: state.revision, version: version, activePauseEnd: pause?.activeEnd(now: now),
            pauseRemaining: pause?.remaining(now: now)
        ))
    }

    func stats(reply: @escaping (Int, Int) -> Void) {
        let counts = state.stats
        reply(counts.allowed, counts.dropped)
    }

    func heartbeat() {
        guard let sequence = authorizeSender() else { return }
        state.heartbeat(connection: sequence)
    }

    func appLeaving(reply: @escaping () -> Void) {
        if let sequence = authorizeSender() {
            onEffects(state.appLeaving(connection: sequence))
        }
        reply()
    }

    func undeterminedNames(reply: @escaping (Int) -> Void) {
        guard authorizeSender() != nil else {
            reply(0)
            return
        }
        reply(state.undeterminedNames)
    }
}
