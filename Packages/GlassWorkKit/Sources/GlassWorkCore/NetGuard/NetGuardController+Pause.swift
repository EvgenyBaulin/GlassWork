import Foundation
import NetGuardCore

public extension NetGuardController {
    var sessionState: SessionState {
        SessionState(pauseEnds: isProtectionPaused ? pauseEnds : pendingPause)
    }

    /// A saved pause waits for the extension to confirm it can end one; until then protection stays on.
    func restore(_ state: SessionState) {
        if !filterSupportsPause, let end = state.pauseEnds, end > Date() {
            pendingPause = end
        } else {
            pauseProtection(until: state.pauseEnds)
        }
    }

    /// Temporary suspension never changes the user's saved protection preference. Refused while the running
    /// extension has not confirmed that it ends a pause by itself: an older one would just keep blocking.
    func pauseProtection(until end: Date?) {
        pauseTask?.cancel()
        pauseTask = nil
        pendingPause = nil
        pauseEnds = end.flatMap { filterSupportsPause && $0 > Date() ? $0 : nil }
        isProtectionPaused = pauseEnds != nil
        coordinator.handle(.settingsChanged(engineSettings))
        reconfigureProxyWatch()
        onSessionChange?()
        guard let pauseEnds else { return }
        pauseTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, pauseEnds.timeIntervalSinceNow)))
            guard !Task.isCancelled else { return }
            self?.pauseProtection(until: nil)
        }
    }

    func resumeProtection() {
        setProtectionEnabled(true)
    }

    func setProtectionEnabled(_ enabled: Bool) {
        pauseProtection(until: nil)
        updateSettings { $0.protectionEnabled = enabled }
    }
}

extension NetGuardController {
    /// What the ping reply says about pauses. A superseded-connection reply says nothing.
    func pauseSupportReported(_ reply: String) {
        guard reply.hasPrefix("NetGuardFilter revision ") else { return }
        filterSupportsPause = FilterVersion.supportsPauseDeadline(pingReply: reply)
        if filterSupportsPause, let pendingPause {
            pauseProtection(until: pendingPause)
        } else if !filterSupportsPause, isProtectionPaused {
            let end = pauseEnds
            pauseProtection(until: nil)
            pendingPause = end
        }
    }
}
