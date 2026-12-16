import Foundation
import GlassWorkCore
import GlassWorkUI
import UserNotifications

/// Notifications from modules, each on the module's own switch.
extension AppModel {
    func checkUsageAndPing() {
        let developer = monitor.developer
        let usage = store.settings.module(.aiUsage)
        if usage?.mode != .off, AIUsageOption.notifies(usage?.options ?? [:]), let reading = developer.aiUsage {
            let now = Date()
            for alert in usageAlerts.update(reading, warnShare: reading.warnLevel, now: now) {
                let text = AIUsageAlertText.make(alert, now: now)
                Task { await Self.notifyIfAllowed(title: text.title, body: text.body, identifier: alert.identifier) }
            }
        }
        if store.settings.module(.ping)?.mode != .off, let sample = developer.ping.latest {
            let host = developer.options.pingHost
            let event = pingOutages.update(host: host, outcome: sample.outcome, at: sample.date)
            switch event {
            case let .down(host):
                Task { await Self.notifyIfAllowed(
                    title: loc("\(host) is unreachable"),
                    body: "",
                    identifier: "ping.\(host)"
                ) }
            case let .recovered(host, downFor):
                let title = loc("\(host) is back (down for \(CompactDuration.format(downFor)))")
                Task { await Self.notifyIfAllowed(title: title, body: "", identifier: "ping.\(host)") }
            case nil:
                break
            }
        }
    }

    /// Network protection pausing or resuming traffic, when the user did not see it happen.
    func checkTrafficPause() {
        guard let netGuard = monitor.netGuard else { return }
        let isFilterOff = netGuard.display == .unprotected(.filterOff)
        if isFilterOff != wasFilterOff {
            wasFilterOff = isFilterOff
            if isFilterOff {
                Task { await Self.notifyIfAllowed(
                    title: loc("Network filter switched off"),
                    body: loc("Traffic is not protected until the filter is on again."),
                    identifier: "netguard.filter"
                ) }
            }
        }
        let isPaused = netGuard.display.isBlocked
        guard isPaused != wasTrafficPaused else { return }
        wasTrafficPaused = isPaused
        let title = isPaused ? loc("Traffic paused") : loc("Traffic resumed")
        let body = isPaused
            ? netGuard.coordinator.lastResult?.country.map { loc("IP in \(NetGuardText.countryName($0))") } ?? ""
            : loc("The country is allowed again")
        Task { await Self.notifyIfAllowed(title: title, body: body, identifier: "netguard") }
    }

    func checkAlerts() {
        let settings = store.settings.alerts
        guard settings.isEnabled else { return }
        let fired = thresholds.update(
            battery: monitor.battery,
            averageCPU: monitor.sensors?.averageCPU,
            settings: settings
        )
        for alert in fired {
            post(alert)
        }
    }

    func post(_ alert: ThresholdAlert) {
        let content = UNMutableNotificationContent()
        switch alert {
        case .lowBattery:
            content.title = loc("Battery is low")
            content.body = monitor.battery.map { Format.percent($0.charge) } ?? ""
        case .highTemperature:
            content.title = loc("Mac is running hot")
            content.body = monitor.sensors?.averageCPU.map(Format.temperature) ?? ""
        }
        let request = UNNotificationRequest(identifier: alert.rawValue, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}
