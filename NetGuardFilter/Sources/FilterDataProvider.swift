import Foundation
import NetGuardCore
import Network
@preconcurrency import NetworkExtension
import os

// @unchecked: NetworkExtension calls in on its own queues. `state` and the listener are lock-protected,
// `timer` and `pathMonitor` are touched only on `timerQueue`, everything else is immutable.
final class FilterDataProvider: NEFilterDataProvider, @unchecked Sendable {
    /// How much data of an inspected flow the system shows per callback. The filter only decides per
    /// chunk (it never needs to see a whole stream), so the largest value keeps callbacks the fewest.
    static let peek = Int.max

    /// Read from this bundle's Info.plist; nil means a build without a signing team.
    private let names = XPCNames.current
    private let state = FilterState(
        appGroup: XPCNames.current?.appGroup,
        identity: SourceIdentity(appRequirement: XPCNames.current?.appRequirement ?? "never")
    )
    /// Set in the start completion, read from the flow and timer queues.
    private let listenerLock = OSAllocatedUnfairLock<XPCListener?>(uncheckedState: nil)
    private var listener: XPCListener? {
        listenerLock.withLockUnchecked { $0 }
    }

    private let timerQueue = DispatchQueue(label: "io.github.evgenybaulin.GlassWork.filter.timer")
    private var timer: DispatchSourceTimer?
    private var pathMonitor: NWPathMonitor?
    private let log = Logger(subsystem: "io.github.evgenybaulin.GlassWork.filter", category: "filter")

    override func startFilter(completionHandler: @escaping (Error?) -> Void) {
        guard names != nil else {
            log.error("start: no signing team in Info.plist, refusing to filter")
            completionHandler(NSError(
                domain: NEFilterErrorDomain,
                code: NEFilterManagerError.configurationInvalid.rawValue
            ))
            return
        }
        // Both directions: flows a local server accepts are judged like the ones apps open.
        let rule = NENetworkRule(
            remoteNetworkEndpoint: nil,
            remotePrefix: 0,
            localNetworkEndpoint: nil,
            localPrefix: 0,
            protocol: .any,
            direction: .any
        )
        let settings = NEFilterSettings(
            rules: [NEFilterRule(networkRule: rule, action: .filterData)],
            defaultAction: .allow
        )
        // NetworkExtension calls the handler once, from its own queue; the SDK lacks Sendable annotations.
        nonisolated(unsafe) let completionHandler = completionHandler
        apply(settings) { [weak self] error in
            if let error {
                self?.log.error("start: apply settings failed: \(error.localizedDescription, privacy: .public)")
            } else {
                self?.startServices()
            }
            completionHandler(error)
        }
    }

    override func stopFilter(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
        log.info("stop: reason \(reason.rawValue, privacy: .public)")
        timerQueue.sync {
            timer?.cancel()
            timer = nil
            pathMonitor?.cancel()
            pathMonitor = nil
        }
        // Swap out under the lock, call XPC after releasing it.
        let old = listenerLock.withLockUnchecked { current -> XPCListener? in defer { current = nil }; return current }
        old?.invalidate()
        completionHandler()
    }

    private func startServices() {
        guard let names else { return }
        let listener = XPCListener(state: state, names: names) { [weak self] effects in
            self?.perform(effects)
        }
        listener.start()
        listenerLock.withLockUnchecked { $0 = listener }

        let source = DispatchSource.makeTimerSource(queue: timerQueue)
        source.schedule(deadline: .now() + 1, repeating: 1)
        source.setEventHandler { [weak self] in self?.tick() }
        source.resume()
        // The filter watches the network itself: the app may learn of a change late, or not run at all.
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            perform(state.pathUpdate(Self.signature(of: path)))
        }
        timerQueue.sync {
            timer = source
            pathMonitor = monitor
        }
        monitor.start(queue: timerQueue)
        log.info("start: filter running")
    }

    private static func signature(of path: NWPath) -> PathSignature {
        PathSignature(
            satisfied: path.status == .satisfied,
            interfaces: path.availableInterfaces.map(\.name),
            gateways: path.gateways.map(\.debugDescription),
            ipv4: path.supportsIPv4,
            ipv6: path.supportsIPv6
        )
    }

    // MARK: Flows

    override func handleNewFlow(_ flow: NEFilterFlow) -> NEFilterNewFlowVerdict {
        let outcome = state.newFlow(flow)
        followUp(outcome.requestCheck, outcome.evicted)
        return Self.verdict(for: outcome.action)
    }

    override func handleOutboundData(
        from flow: NEFilterFlow,
        readBytesStartOffset offset: Int,
        readBytes: Data
    ) -> NEFilterDataVerdict {
        dataVerdict(flow, outbound: true, offset: offset, bytes: readBytes)
    }

    override func handleInboundData(
        from flow: NEFilterFlow,
        readBytesStartOffset offset: Int,
        readBytes: Data
    ) -> NEFilterDataVerdict {
        dataVerdict(flow, outbound: false, offset: offset, bytes: readBytes)
    }

    override func handleOutboundDataComplete(for flow: NEFilterFlow) -> NEFilterDataVerdict {
        completeVerdict(flow, outbound: true)
    }

    override func handleInboundDataComplete(for flow: NEFilterFlow) -> NEFilterDataVerdict {
        completeVerdict(flow, outbound: false)
    }

    private func dataVerdict(_ flow: NEFilterFlow, outbound: Bool, offset: Int, bytes: Data) -> NEFilterDataVerdict {
        let outcome = state.data(flow, outbound: outbound, offset: offset, bytes: bytes)
        followUp(outcome.requestCheck, outcome.evicted)
        switch outcome.action {
        case let .pass(count):
            return NEFilterDataVerdict(passBytes: count, peekBytes: Self.peek)
        case let .wait(count):
            // Nothing passes until the name is known. Whether the next call shows the held bytes again or
            // only the ones after them, the filter keeps its own copy of the prefix.
            return NEFilterDataVerdict(passBytes: 0, peekBytes: count)
        case .drop:
            return .drop()
        case .pause:
            return .pause()
        }
    }

    private func completeVerdict(_ flow: NEFilterFlow, outbound: Bool) -> NEFilterDataVerdict {
        switch state.complete(flow, outbound: outbound) {
        case .allow: .allow()
        case .drop: .drop()
        // The other direction is still open: keep seeing it.
        case .keepInspecting: NEFilterDataVerdict(passBytes: 0, peekBytes: Self.peek)
        // Nothing has passed while the name was read, so the held bytes start at the first unpassed one.
        case let .release(held): NEFilterDataVerdict(passBytes: held, peekBytes: Self.peek)
        }
    }

    // MARK: State changes

    /// After a flow callback: drop forgotten flows that cannot be rebuilt, ask for a check if needed.
    private func followUp(_ requestCheck: Bool, _ evicted: [NEFilterFlow]) {
        drop(evicted)
        if requestCheck {
            listener?.requestCheckNow()
        }
    }

    private func tick() {
        let effects = state.tick()
        if !effects.expired.isEmpty {
            log.info("pause: expired \(effects.expired.count, privacy: .public)")
        }
        perform(effects)
    }

    private func perform(_ effects: FilterState.Engine.Effects) {
        for (flow, kind) in effects.expired {
            switch kind {
            case .newFlow: resumeFlow(flow, with: NEFilterNewFlowVerdict.drop())
            case .data: resumeFlow(flow, with: NEFilterDataVerdict.drop())
            }
        }
        for resume in effects.resumes {
            switch resume.kind {
            case .newFlow:
                resumeFlow(resume.handle, with: Self.verdict(for: resume.decision))
            case let .data(passBytes):
                let verdict: NEFilterDataVerdict = switch resume.dataDecision {
                case .pass: NEFilterDataVerdict(passBytes: passBytes, peekBytes: Self.peek)
                case .drop, .pause: .drop()
                }
                resumeFlow(resume.handle, with: verdict)
            }
        }
        drop(effects.drops)
        if !effects.drops.isEmpty {
            log.info("state: dropped \(effects.drops.count, privacy: .public) open flows")
        }
        // Flows whose name wait ended: their held outbound bytes go out, inspection goes on.
        for (flow, held) in effects.releases {
            guard let socket = flow as? NEFilterSocketFlow else { continue }
            update(socket, using: NEFilterDataVerdict(passBytes: held, peekBytes: Self.peek), for: .outbound)
        }
        if effects.requestCheck {
            listener?.requestCheckNow()
        }
    }

    private func drop(_ flows: [NEFilterFlow]) {
        for flow in flows {
            // Every flow on macOS is a socket flow.
            guard let socket = flow as? NEFilterSocketFlow else { continue }
            update(socket, using: .drop(), for: .any)
        }
    }

    private static func verdict(for decision: FlowDecision) -> NEFilterNewFlowVerdict {
        switch decision {
        case .allow: .allow()
        case .drop: .drop()
        case .inspect:
            .filterDataVerdict(
                withFilterInbound: true,
                peekInboundBytes: peek,
                filterOutbound: true,
                peekOutboundBytes: peek
            )
        case .pauseForFreshCheck:
            // The engine already mapped this to .drop when pausing is off.
            if FilterState.usePauseVerdict {
                .pause()
            } else {
                .drop()
            }
        }
    }
}
