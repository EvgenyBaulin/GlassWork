import Foundation
import NetGuardCore

public extension NetGuardController {
    var sessionState: SessionState {
        SessionState(pauseEnds: isProtectionPaused ? pauseEnds : pendingPause)
    }

    /// Keep protection on until a fresh ping confirms the extension still has this pause.
    func restore(_ state: SessionState) {
        pauseProtection(until: nil)
        guard let end = state.pauseEnds, end > Date() else { return }
        pendingPause = end
        pauseRestoreTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled, let self else { return }
            finishPauseRestore(activeEnd: nil)
        }
        link.requestPing()
    }

    /// Temporary suspension never changes the user's saved protection preference. Refused while the running
    /// extension has not confirmed that it ends a pause by itself: an older one would just keep blocking.
    func pauseProtection(until end: Date?) {
        pauseRestoreTask?.cancel()
        pauseRestoreTask = nil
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
        if pendingPause != nil {
            finishPauseRestore(activeEnd: FilterVersion.activePauseEnd(inPing: reply))
        } else if !filterSupportsPause, isProtectionPaused {
            pauseProtection(until: nil)
        }
    }

    func finishPauseRestore(activeEnd: Date?) {
        guard let pending = pendingPause else { return }
        // The reply carries the end as text, which loses a fraction of a microsecond, so a match keeps the
        // app's own date.
        let confirmed = activeEnd.flatMap { abs($0.timeIntervalSince(pending)) < 1 ? pending : nil }
        pauseProtection(until: confirmed)
        if !isProtectionPaused {
            Task { [weak self] in await self?.coordinator.checkNow() }
        }
    }
}
