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
        applyPause(until: end, timerEnd: end)
    }

    private func applyPause(until end: Date?, timerEnd: Date?) {
        pauseRestoreTask?.cancel()
        pauseRestoreTask = nil
        pauseTask?.cancel()
        pauseTask = nil
        pendingPause = nil
        pauseEnds = end.flatMap { filterSupportsPause && $0 > Date() ? $0 : nil }
        isProtectionPaused = pauseEnds != nil
        watchClock()
        coordinator.handle(.settingsChanged(engineSettings))
        reconfigureProxyWatch()
        onSessionChange?()
        guard pauseEnds != nil, let timerEnd else { return }
        // Capture a monotonic deadline before scheduling the task, so executor delays and wall-clock
        // changes cannot lengthen the restored budget.
        let deadline = ContinuousClock.now.advanced(by: .seconds(max(0, timerEnd.timeIntervalSinceNow)))
        pauseTask = Task { [weak self] in
            try? await Task.sleep(until: deadline, clock: .continuous)
            guard !Task.isCancelled, let self else { return }
            pauseTask = nil
            pauseProtection(until: nil)
            await coordinator.checkNow()
        }
    }

    /// The filter also ends a pause when the wall clock reaches its end; the timer above does not see that
    /// clock, so the app has to, or it would show a pause and skip country checks while traffic is paused.
    internal func expirePauseIfOver() {
        guard let pauseEnds, pauseEnds <= now() else { return }
        pauseProtection(until: nil)
        Task { [weak self] in await self?.coordinator.checkNow() }
    }

    private func watchClock() {
        clockTask?.cancel()
        clockTask = nil
        guard isProtectionPaused else { return }
        let changes = NotificationCenter.default.notifications(named: .NSSystemClockDidChange)
        clockTask = Task { [weak self] in
            for await _ in changes {
                self?.expirePauseIfOver()
            }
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
    func pauseSupportReported(_ reply: String, elapsed: TimeInterval = 0) {
        guard reply.hasPrefix("NetGuardFilter revision ") else { return }
        filterSupportsPause = FilterVersion.supportsPauseDeadline(pingReply: reply)
        if pendingPause != nil {
            finishPauseRestore(
                activeEnd: FilterVersion.activePauseEnd(inPing: reply),
                remaining: FilterVersion.pauseRemaining(inPing: reply), elapsed: elapsed
            )
        } else if !filterSupportsPause, isProtectionPaused {
            pauseProtection(until: nil)
        } else {
            expirePauseIfOver()
        }
    }

    /// Subtract the entire ping round trip as a conservative bound on response age.
    static func restoredPauseEnd(
        pending: Date, activeEnd: Date?, remaining: TimeInterval?, now: Date, elapsed: TimeInterval
    ) -> Date? {
        guard let activeEnd, abs(activeEnd.timeIntervalSince(pending)) < 1,
              let remaining, remaining.isFinite, remaining > 0, elapsed.isFinite
        else { return nil }
        let budget = remaining - max(0, elapsed)
        let end = min(pending, now.addingTimeInterval(budget))
        return budget > 0 && end > now ? end : nil
    }

    func finishPauseRestore(activeEnd: Date?, remaining: TimeInterval? = nil, elapsed: TimeInterval = 0) {
        guard let pending = pendingPause else { return }
        let confirmed = Self.restoredPauseEnd(
            pending: pending, activeEnd: activeEnd, remaining: remaining, now: Date(), elapsed: elapsed
        )
        // Preserve the extension's pause identity in snapshots and session storage; only the app timer
        // is shortened to the remaining monotonic budget.
        applyPause(until: confirmed == nil ? nil : pending, timerEnd: confirmed)
        if !isProtectionPaused {
            Task { [weak self] in await self?.coordinator.checkNow() }
        }
    }
}
