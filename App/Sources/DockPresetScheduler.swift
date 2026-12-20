import AppKit
import Foundation
import GlassWorkCore

/// Switches Dock presets when a scheduled rule starts. A preset picked by hand stays until the next rule starts;
/// at launch the rule in force is applied once. It sleeps until the next start and checks again on waking.
@MainActor
final class DockPresetScheduler {
    private let apply: (DockPresetRule) -> Void
    private var timer: Timer?
    private var wakeObserver: (any NSObjectProtocol)?
    private var rules: [DockPresetRule] = []
    /// The rule and start last applied, so each start switches once.
    private var applied: (id: UUID, start: Date)?

    init(apply: @escaping (DockPresetRule) -> Void) {
        self.apply = apply
    }

    func follow(_ settings: DockSettings) {
        timer?.invalidate()
        timer = nil
        guard settings.isEnabled, settings.followsSchedule, !settings.schedule.isEmpty else {
            if let wakeObserver {
                NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            }
            wakeObserver = nil
            rules = []
            applied = nil
            return
        }
        rules = settings.schedule
        if wakeObserver == nil {
            wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.checkAndSchedule() }
            }
        }
        checkAndSchedule()
    }

    private func checkAndSchedule() {
        timer?.invalidate()
        timer = nil
        guard !rules.isEmpty else { return }
        check(rules)
        let now = Date()
        // No rule ever starting again is odd; look in an hour then.
        let wait = DockPresetSchedule.nextStart(after: now, rules: rules).map { max($0.timeIntervalSince(now), 1) }
            ?? 3600
        let created = Timer.scheduledTimer(withTimeInterval: wait, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkAndSchedule() }
        }
        created.tolerance = TimerTolerance.forDeadline(in: wait)
        timer = created
    }

    private func check(_ rules: [DockPresetRule]) {
        guard let current = DockPresetSchedule.current(at: Date(), rules: rules) else { return }
        if let applied, applied.id == current.rule.id, applied.start == current.start {
            return
        }
        applied = (current.rule.id, current.start)
        apply(current.rule)
    }
}
