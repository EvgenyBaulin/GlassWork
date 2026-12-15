import Foundation
import NetGuardCore
import Network
import NetworkExtension

/// Bookkeeping helpers of `FilterState`. The `inout Inner` ones run with the lock held.
extension FilterState {
    /// An inspected flow whose class was computed for an older rule generation.
    struct Outdated {
        let id: UUID
        let entry: TrackedFlow
        let token: Data?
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

    // MARK: Private (call with the lock held)

    /// A flow that is not (or no longer) remembered: rebuilt from the flow; its name can only be read when
    /// this is its very first outbound chunk.
    static func untracked(_ flow: NEFilterFlow, outbound: Bool, offset: Int, token: Data?, generation: UInt64)
        -> Tracked
    {
        var flowInfo = Self.info(of: flow)
        if !(outbound && offset == 0) {
            flowInfo.nameFinal = true
        }
        // Class and generation are filled in by `FlowInspector.prepare` (generation 0 forces it).
        return Tracked(
            flow: flow as? NEFilterSocketFlow,
            token: token,
            entry: TrackedFlow(info: flowInfo, flowClass: .unaffected, generation: generation &- 1)
        )
    }

    /// The rules changed while the class was computed outside the lock: compute it again (rare).
    static func refresh(
        _ entry: inout TrackedFlow,
        _ core: FilterCore,
        identity: SourceIdentity,
        token: Data?
    ) {
        guard entry.generation != core.generation, entry.flowClass != .awaitingName || entry.info.nameFinal else {
            return
        }
        entry.flowClass = core.decider.classify(entry.info) { identity.source(token: token) }
        entry.generation = core.generation
    }

    static func countUndetermined(_ entry: inout TrackedFlow, _ decider: FlowDecider, _ inner: inout Inner) {
        guard !entry.countedUndetermined, entry.info.nameFinal,
              decider.isUndeterminedName(entry.info, class: entry.flowClass)
        else { return }
        entry.countedUndetermined = true
        inner.undetermined += 1
    }

    static func judge(_ tracked: Tracked, of flow: NEFilterFlow, bytes: Int, _ inner: inout Inner, now: Date)
        -> (DataAction, Bool)
    {
        let id = flow.identifier
        let core = inner.core
        let decision = core.decider.dataDecision(
            for: tracked.entry.flowClass, now: now, appLastSeen: core.appLastSeen, pathChangedAt: core.pathChangedAt
        )
        switch decision {
        case .pass:
            return (.pass(bytes), false)
        case .drop:
            inner.flows.removeValue(forKey: id)
            inner.dropped += 1
            return (.drop, false)
        case .pause:
            inner.flows.removeValue(forKey: id)
            guard usePauseVerdict else {
                inner.dropped += 1
                return (.drop, false)
            }
            inner.pausedOrder.add(id, at: now)
            inner.paused[id] = Paused(
                flow: flow, token: tracked.token, entry: tracked.entry, kind: .data(passBytes: bytes), addedAt: now
            )
            return (.pause, takeCheckSlot(&inner, now: now))
        }
    }

    /// Re-decides paused flows older than the grace period. Those still pausing are re-added with their
    /// original time (the expiry clock keeps running); the rest are returned for resumption.
    static func redecidePaused(_ inner: inout Inner, identity: SourceIdentity, now: Date) -> [Resume] {
        var out: [Resume] = []
        for id in inner.pausedOrder.drain(olderThan: pauseResumeGrace, now: now) {
            guard var paused = inner.paused[id] else { continue }
            refresh(&paused.entry, inner.core, identity: identity, token: paused.token)
            guard let resume = resumption(of: paused, &inner, now: now) else {
                inner.pausedOrder.add(id, at: paused.addedAt)
                inner.paused[id] = paused
                continue
            }
            inner.paused.removeValue(forKey: id)
            let keepsInspecting = switch paused.kind {
            case .newFlow: resume.decision == .inspect
            case .data: resume.dataDecision == .pass
            }
            if keepsInspecting {
                track(
                    id,
                    Tracked(flow: paused.flow as? NEFilterSocketFlow, token: paused.token, entry: paused.entry),
                    &inner
                )
            }
            out.append(resume)
        }
        return out
    }

    /// The new verdict of a paused flow, counted; nil while it still has to wait.
    private static func resumption(of paused: Paused, _ inner: inout Inner, now: Date) -> Resume? {
        let core = inner.core
        switch paused.kind {
        case .newFlow:
            let decision = core.decider.decision(
                for: paused.entry.flowClass, unconnected: paused.entry.info.unconnected, now: now,
                appLastSeen: core.appLastSeen, pathChangedAt: core.pathChangedAt
            )
            switch decision {
            case .pauseForFreshCheck: return nil
            case .drop: inner.dropped += 1
            case .allow, .inspect: inner.allowed += 1
            }
            return Resume(flow: paused.flow, kind: .newFlow, decision: decision, dataDecision: .pass)
        case .data:
            let decision = core.decider.dataDecision(
                for: paused.entry.flowClass, now: now, appLastSeen: core.appLastSeen,
                pathChangedAt: core.pathChangedAt
            )
            switch decision {
            case .pause: return nil
            case .drop: inner.dropped += 1
            case .pass: break
            }
            return Resume(flow: paused.flow, kind: paused.kind, decision: .inspect, dataDecision: decision)
        }
    }

    static func takeCheckSlot(_ inner: inout Inner, now: Date) -> Bool {
        if let last = inner.lastCheckRequest, now.timeIntervalSince(last) >= 0,
           now.timeIntervalSince(last) < checkNowInterval
        {
            return false
        }
        inner.lastCheckRequest = now
        return true
    }

    /// Remembers an inspected flow; beyond `flowCacheLimit` the oldest are forgotten. The order list keeps
    /// ids of finished flows until they reach its head or it is compacted, so this stays O(1) amortized.
    static func track(_ id: UUID, _ tracked: Tracked, _ inner: inout Inner) {
        if inner.flows.updateValue(tracked, forKey: id) == nil {
            inner.flowOrder.append(id)
        }
        while inner.flows.count > flowCacheLimit, inner.orderHead < inner.flowOrder.count {
            inner.flows.removeValue(forKey: inner.flowOrder[inner.orderHead])
            inner.orderHead += 1
        }
        if inner.flowOrder.count - inner.orderHead > 2 * flowCacheLimit || inner.orderHead > flowCacheLimit {
            let flows = inner.flows
            inner.flowOrder = inner.flowOrder[inner.orderHead...].filter { flows[$0] != nil }
            inner.orderHead = 0
        }
    }
}
