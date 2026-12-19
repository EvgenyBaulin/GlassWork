import AppKit
import GlassWorkCore

/// Shows the hidden menu bar items for a moment when something worth a look happens, and keeps the count of
/// hidden items on the separator.
///
/// The battery, the VPN and the calendar come from the monitor's readings. The count and the hidden items' own
/// changes need the menu bar read through Accessibility, which happens every `interval` and only while one of
/// those options is on: reading every app's items is cheap, but not free.
@MainActor
final class HiddenBarWatcher {
    private unowned let model: AppModel
    private unowned let bar: StatusBarController
    private var settings = HidingSettings.off
    private var watch = HiddenBarPeekWatch()
    /// What the hidden items said at the last reading of the menu bar.
    private var hiddenStatus: [String: String]?
    private var reading: Task<Void, Never>?
    private var eventTimer: Task<Void, Never>?
    private var eventDue: Date?
    private var observers: [NSObjectProtocol] = []
    private var isAsleep = false

    private static let interval = Duration.seconds(15)
    /// The menu bar needs a moment to lay out after an app starts or quits, or the bar collapses.
    private static let settle = Duration.seconds(1)

    init(model: AppModel, bar: StatusBarController) {
        self.model = model
        self.bar = bar
        observe()
    }

    private var readsMenuBar: Bool {
        settings.isEnabled && (settings.showsHiddenCount || settings.peeksOnItemChange) && !isAsleep
    }

    func apply(_ hiding: HidingSettings) {
        let wasReading = readsMenuBar
        let countTurnedOn = hiding.showsHiddenCount && !settings.showsHiddenCount
        settings = hiding
        if !(hiding.isEnabled && hiding.showsHiddenCount) {
            bar.showHiddenCount(nil)
        }
        if !hiding.peeksOnItemChange {
            hiddenStatus = nil
        }
        if readsMenuBar != wasReading || (readsMenuBar && (reading == nil || countTurnedOn)) {
            restartReading(after: .zero)
        }
        check()
    }

    /// Reads the menu bar shortly, instead of waiting for the next turn.
    func readSoon() {
        guard readsMenuBar else { return }
        restartReading(after: Self.settle)
    }

    /// Compares the latest readings with the ones before and shows the hidden items when something changed.
    func check() {
        let monitor = model.monitor
        let now = Date()
        let current = HiddenBarPeekReading(
            isOnBattery: monitor.battery.map { !$0.isOnAC },
            isVPNConnected: monitor.developer.vpn?.isConnected,
            events: monitor.agenda.events,
            hiddenLabels: settings.peeksOnItemChange ? hiddenStatus : nil
        )
        let reasons = watch.update(current, settings: settings, now: now)
        // The Hidden Bar already shows every hidden item.
        if let seconds = HiddenBarPeekWatch.seconds(for: reasons, settings: settings), !bar.hiddenBar.isOpen {
            bar.peekHidden(seconds: seconds)
        }
        scheduleNextEvent(now: now)
    }

    /// Wakes when the next event comes within reach, as the monitor may not read anything just then.
    private func scheduleNextEvent(now: Date) {
        let due = watch.nextEventDue(model.monitor.agenda.events, settings: settings, now: now)
        // Checked after every reading of the monitor: the timer is set again only when the moment moved.
        guard due != eventDue else { return }
        eventDue = due
        eventTimer?.cancel()
        eventTimer = nil
        guard let due else { return }
        eventTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, due.timeIntervalSinceNow) + 0.5))
            guard !Task.isCancelled else { return }
            self?.eventDue = nil
            self?.check()
        }
    }

    // MARK: Reading the menu bar

    private func restartReading(after delay: Duration) {
        reading?.cancel()
        reading = nil
        guard readsMenuBar else {
            hiddenStatus = nil
            // Not read while the screens sleep: a count from before may be wrong by the time they wake.
            bar.showHiddenCount(nil)
            return
        }
        reading = Task { [weak self] in
            try? await Task.sleep(for: delay)
            while !Task.isCancelled {
                await self?.readMenuBar()
                try? await Task.sleep(for: Self.interval)
            }
        }
    }

    private func readMenuBar() async {
        // Without Accessibility nothing can be read: no count rather than a wrong one.
        guard Accessibility.isTrusted else {
            hiddenStatus = nil
            bar.showHiddenCount(nil)
            return
        }
        let items = await bar.hiddenBar.currentItems()
        guard !Task.isCancelled, readsMenuBar else { return }
        if settings.showsHiddenCount {
            bar.showHiddenCount(HiddenBarItems.hiddenCount(items))
        }
        if settings.peeksOnItemChange {
            hiddenStatus = HiddenBarItems.hiddenStatus(items)
            check()
        }
    }

    // MARK: Apps and sleep

    private func observe() {
        let center = NSWorkspace.shared.notificationCenter
        let changes = [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification]
        observers = changes.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.readSoon() }
            }
        }
        observers.append(center.addObserver(
            forName: NSWorkspace.screensDidSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.setAsleep(true) }
        })
        observers.append(center.addObserver(
            forName: NSWorkspace.screensDidWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.setAsleep(false) }
        })
    }

    /// Nobody sees the menu bar while the screens sleep: no reading then.
    private func setAsleep(_ asleep: Bool) {
        guard asleep != isAsleep else { return }
        isAsleep = asleep
        restartReading(after: asleep ? .zero : Self.settle)
    }
}
