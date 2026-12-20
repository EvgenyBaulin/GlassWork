import AppKit
import Foundation
import GlassWorkCore

/// Switches to dark after sunset and to light after sunrise while the Appearance module follows the sun.
///
/// It sleeps until the next sunrise or sunset, and looks again right after the Mac wakes: a timer set for a
/// moment far ahead may fire late then. While the place is not known yet it looks once a minute. It acts only once
/// the sunrise or sunset it was waiting for has passed, so a click on the Appearance item holds until then, and a
/// sunrise slept through is still applied on waking.
@MainActor
final class SunAppearanceScheduler {
    private var timer: Timer?
    private var wakeObserver: (any NSObjectProtocol)?
    private var isOn = false
    private var nextEvent: Date?
    private var place: () -> WeatherPlace? = { nil }

    private static let searchInterval: TimeInterval = 60

    /// Starts or stops with the option. `place` is asked again at every look, since a position may arrive later.
    func apply(isOn: Bool, place: @escaping () -> WeatherPlace?) {
        self.place = place
        self.isOn = isOn
        guard isOn else {
            timer?.invalidate()
            timer = nil
            nextEvent = nil
            if let wakeObserver {
                NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            }
            wakeObserver = nil
            return
        }
        guard timer == nil else { return }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.look() }
        }
        look()
    }

    private func look(at date: Date = Date()) {
        timer?.invalidate()
        timer = nil
        guard isOn else { return }
        if let place = place() {
            let result = SunAppearance.look(
                at: date,
                latitude: place.latitude,
                longitude: place.longitude,
                nextEvent: nextEvent
            )
            nextEvent = result.nextEvent
            if let dark = result.dark, dark != Appearance.isDark {
                Appearance.set(dark: dark)
            }
        }
        schedule(from: date)
    }

    /// One timer, at the next event when it is known.
    private func schedule(from date: Date) {
        let wait = nextEvent.map { max($0.timeIntervalSince(date) + 1, 1) } ?? Self.searchInterval
        let created = Timer.scheduledTimer(withTimeInterval: wait, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.look() }
        }
        created.tolerance = TimerTolerance.forDeadline(in: wait)
        timer = created
    }
}
