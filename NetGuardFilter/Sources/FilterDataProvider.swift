import Foundation
import NetGuardCore
@preconcurrency import NetworkExtension
import os

// @unchecked: NetworkExtension calls in on its own queues. `state` and the listener are lock-protected,
// `timer` is touched only on `timerQueue`, everything else is immutable.
final class FilterDataProvider: NEFilterDataProvider, @unchecked Sendable {
    /// Read from this bundle's Info.plist; nil means a build without a signing team.
    private let names = XPCNames.current
    private let state = FilterState(appGroup: XPCNames.current?.appGroup)
    /// Set in the start completion, read from the flow and timer queues.
    private let listenerLock = OSAllocatedUnfairLock<XPCListener?>(uncheckedState: nil)
    private var listener: XPCListener? {
        listenerLock.withLockUnchecked { $0 }
    }

    private let timerQueue = DispatchQueue(label: "io.github.evgenybaulin.GlassWork.filter.timer")
    private var timer: DispatchSourceTimer?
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
        let rule = NENetworkRule(
            remoteNetworkEndpoint: nil,
            remotePrefix: 0,
            localNetworkEndpoint: nil,
            localPrefix: 0,
            protocol: .any,
            direction: .outbound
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
        }
        // Swap out under the lock, call XPC after releasing it.
        let old = listenerLock.withLockUnchecked { current -> XPCListener? in defer { current = nil }; return current }
        old?.invalidate()
        completionHandler()
    }

    private func startServices() {
        guard let names else { return }
        let listener = XPCListener(state: state, names: names) { [weak self] resumes in
            self?.resume(resumes)
        }
        listener.start()
        listenerLock.withLockUnchecked { $0 = listener }

        let source = DispatchSource.makeTimerSource(queue: timerQueue)
        source.schedule(deadline: .now() + 1, repeating: 1)
        source.setEventHandler { [weak self] in self?.tick() }
        source.resume()
        timerQueue.sync { timer = source }
        log.info("start: filter running")
    }

    // MARK: Flows

    override func handleNewFlow(_ flow: NEFilterFlow) -> NEFilterNewFlowVerdict {
        let info = FilterState.info(of: flow)
        let (decision, requestCheck) = state.decideNew(flow, info: info)
        if requestCheck {
            listener?.requestCheckNow()
        }
        return Self.verdict(for: decision)
    }

    override func handleOutboundData(
        from flow: NEFilterFlow,
        readBytesStartOffset _: Int,
        readBytes: Data
    ) -> NEFilterDataVerdict {
        if state.shouldDropOutbound(flow.identifier, fallback: { FilterState.info(of: flow) }) {
            state.forget(flow.identifier)
            return .drop()
        }
        return NEFilterDataVerdict(passBytes: readBytes.count, peekBytes: Int.max)
    }

    override func handleOutboundDataComplete(for flow: NEFilterFlow) -> NEFilterDataVerdict {
        state.forget(flow.identifier)
        return .allow()
    }

    // MARK: Pause bookkeeping

    private func tick() {
        let tick = state.tick()
        for flow in tick.expired {
            resumeFlow(flow, with: NEFilterNewFlowVerdict.drop())
        }
        resume(tick.resumes)
        if !tick.expired.isEmpty {
            log.info("pause: expired \(tick.expired.count, privacy: .public)")
        }
        if tick.requestCheck {
            listener?.requestCheckNow()
        }
    }

    private func resume(_ resumes: [FilterState.Resume]) {
        for resume in resumes {
            resumeFlow(resume.flow, with: Self.verdict(for: resume.decision))
        }
    }

    private static func verdict(for decision: FlowDecision) -> NEFilterNewFlowVerdict {
        switch decision {
        case .allow: .allow()
        case .drop: .drop()
        case .inspect:
            .filterDataVerdict(
                withFilterInbound: false,
                peekInboundBytes: 0,
                filterOutbound: true,
                peekOutboundBytes: Int.max
            )
        case .pauseForFreshCheck:
            // FilterState already mapped this to .drop when usePauseVerdict is false.
            if FilterState.usePauseVerdict {
                .pause()
            } else {
                .drop()
            }
        }
    }
}
