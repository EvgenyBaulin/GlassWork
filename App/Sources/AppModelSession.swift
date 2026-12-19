import Foundation
import GlassWorkCore
import os

extension AppModel {
    /// Restore before polling starts, then subscribe to mutations instead of writing on every poll.
    func restoreSession() {
        var legacy = SessionState()
        legacy.everyday = monitor.everyday.sessionState
        let saved: SessionState
        do {
            saved = try sessionStore.load() ?? legacy
        } catch {
            Logger.session.error("Cannot read session: \(error.localizedDescription, privacy: .public)")
            saved = legacy
        }
        let plan = SessionRestorePlan(
            saved: saved,
            bootTime: sessionBootTime,
            now: Date(),
            behavior: store.settings.sessionRestore
        )
        monitor.everyday.restore(plan.state.everyday)
        fans.restore(plan.state.fans)
        // The user's own "Default mode on launch" still applies when nothing is restored.
        if plan.state.fans.mode == .auto { fans.applyLaunchMode() }
        charging.restore(plan.state.charging)
        monitor.netGuard?.restore(plan.state.netGuard)
        // Commit finished timer IDs before delivering notifications, so another launch cannot repeat them.
        saveSession()
        monitor.everyday.onSessionChange = { [weak self] in self?.saveSession() }
        fans.onSessionChange = { [weak self] in self?.saveSession() }
        charging.onSessionChange = { [weak self] in self?.saveSession() }
        monitor.netGuard?.onSessionChange = { [weak self] in self?.saveSession() }
        plan.finishedWhileAway.forEach { monitor.everyday.onTimerFinished?($0) }
        if store.settings.sessionRestore == .withUndo, plan.hasRestoredState {
            let finished = Set(plan.finishedWhileAway.map(\.id))
            // Charging reads the current battery before deciding whether a top-up still applies.
            Task { [weak self] in
                guard let self else { return }
                await charging.step()
                let state = currentSession()
                sessionUndo.show(state: state, newlyFinished: finished) { [weak self] in
                    self?.cancelRestoredSession()
                }
            }
        }
    }

    func currentSession() -> SessionState {
        var state = SessionState(bootTime: sessionBootTime)
        state.everyday = monitor.everyday.sessionState
        state.fans = fans.sessionState
        state.charging = charging.sessionState
        state.netGuard = monitor.netGuard?.sessionState ?? .init()
        return state
    }

    func saveSession() {
        do {
            try sessionStore.save(currentSession())
        } catch {
            Logger.session.error("Cannot save session: \(error.localizedDescription, privacy: .public)")
        }
    }

    func cancelRestoredSession() {
        monitor.everyday.restore(.init(), suppressingTriggers: true)
        fans.restore(.init())
        charging.restore(.init())
        monitor.netGuard?.resumeProtection()
        saveSession()
    }
}

private extension Logger {
    static let session = Logger(subsystem: "io.github.evgenybaulin.GlassWork", category: "session")
}
