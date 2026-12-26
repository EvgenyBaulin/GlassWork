import Foundation
import NetGuardCore
import Network
import NetworkExtension
import os

// @unchecked: `engine` and `writer` are lock-protected, the rest is immutable.
/// Connects NetworkExtension flows to the policy in `FilterEngine`: describes a flow for it, keeps the
/// snapshot in the App Group storage, and logs.
final class FilterState: @unchecked Sendable {
    typealias Engine = FilterEngine<NEFilterFlow>

    static let snapshotKey = "guardSnapshot"
    static let configuredKey = "guardConfigured"
    static let pauseKey = "guardPause"

    /// If `.pause()` turns out not to work for socket flows on device, set this to `false`: pauses then
    /// become drops (fail closed).
    static let usePauseVerdict = true

    let engine: Engine
    /// Writes the snapshot to the App Group storage outside the engine's lock, in adoption order.
    private let writer: SnapshotWriter
    let log = Logger(subsystem: "io.github.evgenybaulin.GlassWork.filter", category: "filter")
    private let defaults: UserDefaults?
    private let storedPause = OSAllocatedUnfairLock<PauseRecord?>(initialState: nil)

    /// `appGroup` is nil only in a misconfigured build, which the provider refuses to start.
    init(appGroup: String?, identity: SourceIdentity) {
        let defaults = appGroup.flatMap { UserDefaults(suiteName: $0) }
        writer = SnapshotWriter { Self.store($0, in: defaults) }
        let stored = defaults?.data(forKey: Self.snapshotKey)
        let configured = defaults?.object(forKey: Self.configuredKey) as? Bool
        let pause = defaults?.data(forKey: Self.pauseKey)
            .flatMap { try? JSONDecoder().decode(PauseRecord.self, from: $0) }
        let core = FilterCore(stored: stored, configured: configured, pause: pause)
        self.defaults = defaults
        storedPause.withLock { $0 = pause }
        var limits = Engine.Limits()
        limits.usePauseVerdict = Self.usePauseVerdict
        engine = Engine(core: core, limits: limits) { identity.source(token: $0) }
        log.info(
            "boot: \(String(describing: core.boot), privacy: .public), revision \(core.snapshot.revision, privacy: .public)"
        )
    }

    // MARK: App messages

    /// Decodes (outside the lock) and adopts `data` from the connection with accept sequence `connection`.
    /// Returns whether it was accepted, and the flows to resume or drop under the new state.
    func apply(_ data: Data, connection: UInt64, now: Date = Date()) -> (accepted: Bool, effects: Engine.Effects) {
        let prepared = FilterCore.prepare(data, current: engine.core.decider)
        let applied = engine.apply(prepared, data: data, connection: connection, now: now)
        persistPause()
        writer.persist(applied.persist, sequence: applied.sequence)
        switch applied.result {
        case .adopted:
            log.info("apply: revision \(prepared?.snapshot.revision ?? -1, privacy: .public)")
            return (true, applied.effects)
        case .ignoredStale:
            return (true, applied.effects)
        case .rejectedOldConnection:
            log.error("apply: rejected from superseded connection")
            return (false, applied.effects)
        case .undecodable:
            log.error("apply: snapshot could not be read, everything not exempt is paused")
            return (false, applied.effects)
        }
    }

    /// Writes outside the flow lock (see `SnapshotWriter`).
    private static func store(_ persist: FilterCore.Persist, in defaults: UserDefaults?) {
        switch persist {
        case let .store(data, configured):
            defaults?.set(data, forKey: snapshotKey)
            defaults?.set(configured, forKey: configuredKey)
        case .clearSnapshot:
            defaults?.removeObject(forKey: snapshotKey)
            defaults?.set(true, forKey: configuredKey)
        }
    }

    func heartbeat(connection: UInt64, now: Date = Date()) {
        engine.heartbeat(connection: connection, now: now)
    }

    func appLeaving(connection: UInt64, now: Date = Date()) -> Engine.Effects {
        guard let effects = engine.appLeaving(connection: connection, now: now) else { return Engine.Effects() }
        log.info("app: leaving")
        return effects
    }

    func pathUpdate(_ signature: PathSignature, now: Date = Date()) -> Engine.Effects {
        guard let effects = engine.pathUpdate(signature, now: now) else { return Engine.Effects() }
        log.info("path: changed, affected flows wait for a newer good check")
        return effects
    }

    var revision: Int {
        engine.core.snapshot.revision
    }

    var stats: (allowed: Int, dropped: Int) {
        engine.stats
    }

    var undeterminedNames: Int {
        engine.undeterminedNames
    }

    // MARK: Flows

    func newFlow(_ flow: NEFilterFlow, now: Date = Date()) -> Engine.Outcome<FlowDecision> {
        engine.newFlow(
            flow, id: flow.identifier, info: Self.info(of: flow), token: SourceIdentity.token(of: flow), now: now
        )
    }

    func data(_ flow: NEFilterFlow, outbound: Bool, offset: Int, bytes: Data, now: Date = Date())
        -> Engine.Outcome<Engine.DataAction>
    {
        let chunk = Engine.Chunk(handle: flow, id: flow.identifier, outbound: outbound, offset: offset, bytes: bytes)
        return engine.data(chunk, now: now) { (Self.info(of: flow), SourceIdentity.token(of: flow)) }
    }

    func complete(_ flow: NEFilterFlow, outbound: Bool, now: Date = Date()) -> Engine.CompleteAction {
        engine.complete(id: flow.identifier, outbound: outbound, now: now)
    }

    func tick(now: Date = Date()) -> Engine.Effects {
        let effects = engine.tick(now: now)
        persistPause()
        return effects
    }

    /// Stores the pause record when it changed. Read under the storage lock, so the latest one wins.
    private func persistPause() {
        storedPause.withLockUnchecked { stored in
            let record = engine.pauseRecord
            guard record != stored else { return }
            stored = record
            defaults?.set(record.flatMap { try? JSONEncoder().encode($0) }, forKey: Self.pauseKey)
        }
    }

    // MARK: Flow info

    /// FlowInfo from a flow: host = `remoteHostname ?? url.host`, endpoint from `remoteFlowEndpoint`.
    static func info(of flow: NEFilterFlow) -> FlowInfo {
        let inbound = flow.direction == .inbound
        guard let socket = flow as? NEFilterSocketFlow else {
            return FlowInfo(host: flow.url?.host, remoteIP: nil, remotePort: 0, transport: .other, inbound: inbound)
        }
        let transport: FlowTransport = switch socket.socketProtocol {
        case IPPROTO_TCP: .tcp
        case IPPROTO_UDP: .udp
        default: .other
        }
        let host = socket.remoteHostname ?? flow.url?.host
        // Only outbound TCP without a name waits for its first bytes.
        let nameFinal = host != nil || transport != .tcp || inbound
        guard let endpoint = socket.remoteFlowEndpoint, case let .hostPort(endpointHost, port) = endpoint else {
            // Unconnected UDP: no endpoint yet.
            return FlowInfo(
                host: host, remoteIP: nil, remotePort: 0, transport: transport, inbound: inbound, nameFinal: nameFinal
            )
        }
        let address: String? = switch endpointHost {
        case let .ipv4(ipv4): "\(ipv4)"
        case let .ipv6(ipv6): "\(ipv6)"
        case let .name(name, _): (IPv4Address(name) != nil || IPv6Address(name) != nil) ? name : nil
        @unknown default: nil
        }
        return FlowInfo(
            host: host, remoteIP: address, remotePort: Int(port.rawValue), transport: transport, inbound: inbound,
            nameFinal: nameFinal
        )
    }
}
