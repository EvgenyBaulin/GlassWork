import Foundation
import NetGuardCore
import Network
import NetworkExtension

/// Bookkeeping helpers of `FilterState`. The `inout Inner` ones run with the lock held and never evaluate
/// rules (classification happens outside the lock).
extension FilterState {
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

    // MARK: Lock held

    /// A flow that is not (or no longer) remembered: rebuilt from the flow; its name can only be read when
    /// this is its very first outbound chunk. Its class is computed by `FlowInspector.prepare` (the
    /// generation never matches, which forces it).
    static func untracked(_ flow: NEFilterFlow, outbound: Bool, offset: Int, token: Data?)
        -> FlowTable<NEFilterSocketFlow>.Entry
    {
        var flowInfo = Self.info(of: flow)
        if !(outbound && offset == 0) {
            flowInfo.nameFinal = true
        }
        return FlowTable.Entry(
            handle: flow as? NEFilterSocketFlow,
            token: token,
            flow: TrackedFlow(info: flowInfo, flowClass: .unaffected, generation: .max)
        )
    }

    /// Registers a new flow under its decision.
    static func admit(_ flow: NEFilterFlow, token: Data?, entry: TrackedFlow, _ inner: inout Inner, now: Date)
        -> Outcome<FlowDecision>
    {
        var entry = entry
        let core = inner.core
        var decision = core.decider.decision(
            for: entry.flowClass, unconnected: entry.info.unconnected, now: now,
            appLastSeen: core.appLastSeen, pathChangedAt: core.pathChangedAt
        )
        if decision == .pauseForFreshCheck, !usePauseVerdict {
            decision = .drop
        }
        switch decision {
        case .pauseForFreshCheck:
            inner.table.noteUndetermined(&entry, decider: core.decider)
            inner.pausedOrder.add(flow.identifier, at: now)
            inner.paused[flow.identifier] = Paused(flow: flow, token: token, entry: entry, kind: .newFlow, addedAt: now)
            return Outcome(action: decision, requestCheck: takeCheckSlot(&inner, now: now))
        case .inspect:
            let stored = FlowTable.Entry(handle: flow as? NEFilterSocketFlow, token: token, flow: entry)
            inner.table.commit(flow.identifier, stored, expected: nil, decider: core.decider)
            inner.allowed += 1
        case .allow:
            inner.allowed += 1
        case .drop:
            inner.table.noteUndetermined(&entry, decider: core.decider)
            inner.dropped += 1
        }
        return Outcome(action: decision, evicted: inner.table.takeEvicted())
    }

    /// Judges a chunk of a stored flow with a current class.
    static func judge(
        _ entry: FlowTable<NEFilterSocketFlow>.Entry,
        _ flow: NEFilterFlow,
        bytes: Int,
        _ inner: inout Inner,
        now: Date
    ) -> Outcome<DataAction> {
        let id = flow.identifier
        let core = inner.core
        let decision = core.decider.dataDecision(
            for: entry.flow.flowClass, now: now, appLastSeen: core.appLastSeen, pathChangedAt: core.pathChangedAt,
            firstAuthorization: entry.flow.firstAuthorization
        )
        switch decision {
        case .pass:
            if entry.flow.authorizationPending {
                var authorized = entry
                authorized.flow.authorizationPending = false
                inner.table.commit(id, authorized, expected: entry.revision, decider: core.decider)
            }
            return Outcome(action: .pass(bytes), evicted: inner.table.takeEvicted())
        case .drop:
            inner.table.remove(id)
            inner.dropped += 1
            return Outcome(action: .drop, evicted: inner.table.takeEvicted())
        case .pause:
            inner.table.remove(id)
            guard usePauseVerdict else {
                inner.dropped += 1
                return Outcome(action: .drop, evicted: inner.table.takeEvicted())
            }
            inner.pausedOrder.add(id, at: now)
            inner.paused[id] = Paused(
                flow: flow, token: entry.token, entry: entry.flow, kind: .data(passBytes: bytes), addedAt: now
            )
            return Outcome(action: .pause, requestCheck: takeCheckSlot(&inner, now: now))
        }
    }

    enum Ending {
        case outbound, inbound
        /// The end of the outbound data of a flow whose name was just settled from its held bytes: its
        /// first authorization, so the held bytes go out or the flow is dropped.
        case settledName
    }

    /// The last data in one direction.
    static func finish(
        _ id: UUID,
        _ entry: FlowTable<NEFilterSocketFlow>.Entry,
        _ ending: Ending,
        _ inner: inout Inner,
        now: Date
    ) -> CompleteAction {
        let settling = ending == .settledName
        let core = inner.core
        let decision = core.decider.dataDecision(
            for: entry.flow.flowClass, now: now, appLastSeen: core.appLastSeen, pathChangedAt: core.pathChangedAt,
            firstAuthorization: settling || entry.flow.firstAuthorization
        )
        guard decision == .pass else {
            // Nothing more will come in this direction to wait for: a pause is a drop here.
            inner.table.remove(id)
            inner.dropped += 1
            return .drop
        }
        if settling {
            inner.table.remove(id)
            return .allow
        }
        var done = entry
        if ending == .outbound {
            done.outboundDone = true
        } else {
            done.inboundDone = true
        }
        if done.outboundDone, done.inboundDone {
            inner.table.remove(id)
            return .allow
        }
        inner.table.commit(id, done, expected: entry.revision, decider: core.decider)
        return .keepInspecting
    }

    /// Re-decides paused flows older than the grace period. Those still pausing (or whose class is from
    /// older rules, re-classified on the next tick) are re-added with their original time (the expiry clock
    /// keeps running); the rest are returned for resumption.
    static func redecidePaused(_ inner: inout Inner, now: Date) -> [Resume] {
        var out: [Resume] = []
        for id in inner.pausedOrder.drain(olderThan: pauseResumeGrace, now: now) {
            guard let paused = inner.paused[id] else { continue }
            guard paused.entry.generation == inner.core.generation,
                  let resume = resumption(of: paused, &inner, now: now)
            else {
                inner.pausedOrder.add(id, at: paused.addedAt)
                continue
            }
            inner.paused.removeValue(forKey: id)
            let keepsInspecting = switch paused.kind {
            case .newFlow: resume.decision == .inspect
            case .data: resume.dataDecision == .pass
            }
            if keepsInspecting {
                var entry = paused.entry
                if case .data = paused.kind {
                    entry.authorizationPending = false
                }
                let stored = FlowTable.Entry(
                    handle: paused.flow as? NEFilterSocketFlow,
                    token: paused.token,
                    flow: entry
                )
                inner.table.commit(id, stored, expected: nil, decider: inner.core.decider)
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
                pathChangedAt: core.pathChangedAt, firstAuthorization: paused.entry.firstAuthorization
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
}
