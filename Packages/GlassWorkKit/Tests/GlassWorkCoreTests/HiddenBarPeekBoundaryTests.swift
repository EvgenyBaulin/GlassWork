import Foundation
@testable import GlassWorkCore
import Testing

struct HiddenBarPeekBoundaryTests {
    private let now = Date(timeIntervalSince1970: 1000)

    @Test(arguments: [false, true].flatMap { enabled in
        [false, true].flatMap { battery in [false, true].map { (enabled, battery, $0) } }
    })
    func onlyObservedEnabledEdgesAreReported(enabled: Bool, battery: Bool, vpn: Bool) {
        var settings = HidingSettings()
        settings.isEnabled = enabled
        settings.peeksOnBattery = battery
        settings.peeksOnVPN = vpn
        var watch = HiddenBarPeekWatch()
        #expect(watch.update(.init(isOnBattery: false, isVPNConnected: false), settings: settings, now: now).isEmpty)
        let reading = HiddenBarPeekReading(isOnBattery: true, isVPNConnected: true)
        let reasons = watch.update(reading, settings: settings, now: now.addingTimeInterval(1))
        #expect(reasons.contains(.unplugged) == (enabled && battery))
        #expect(reasons.contains(.vpnConnected) == (enabled && vpn))
        #expect(watch.update(reading, settings: settings, now: now.addingTimeInterval(2)).isEmpty)
    }

    @Test(arguments: [149.0, 150, 151], [false, true])
    func itemLabelStabilityBoundary(seconds: Double, interrupted: Bool) {
        var settings = HidingSettings()
        settings.isEnabled = true
        settings.peeksOnItemChange = true
        var watch = HiddenBarPeekWatch()
        _ = watch.update(.init(hiddenLabels: ["item": "old"]), settings: settings, now: now)
        if interrupted {
            _ = watch.update(.init(hiddenLabels: [:]), settings: settings, now: now.addingTimeInterval(1))
        }
        let reasons = watch.update(
            .init(hiddenLabels: ["item": "new"]),
            settings: settings,
            now: now.addingTimeInterval(seconds)
        )
        #expect(reasons.contains(.itemChanged) == (!interrupted && seconds >= 150))
    }
}
