import AppKit
@testable import GlassWorkCore
@testable import GlassWorkUI
import SnapshotTesting
import SwiftUI
import Testing

/// The charging controls in the Battery panel and in Settings.
/// Pixel snapshots depend on the exact macOS and Xcode version, so they run locally only.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct ChargingSnapshotTests {
    /// A Mac with both switches, as newer firmware has.
    private let both = ChargeCapabilities(chargeSwitch: .chte, adapterSwitch: .chie)
    /// This MacBook Pro on macOS 27.3: only the adapter switch, and macOS's own limit at 80 %.
    private let adapterOnly = ChargeCapabilities(adapterSwitch: .chie, systemLimit: 80)

    private var limitOn: ChargingSettings {
        var settings = ChargingSettings()
        settings.isEnabled = true
        settings.isTopUpEnabled = true
        settings.isDischargeEnabled = true
        return settings
    }

    private let held = BatterySample(
        charge: 0.8, isCharging: false, isOnAC: true, health: 0.91, cycleCount: 312, temperature: 30.5,
        adapterWatts: 140, isAdapterConnected: true, isCharged: false, notChargingReason: 0
    )

    private func panel(_ battery: BatterySample, charging: ChargingPanelState?) -> some View {
        BatteryPanelContent(battery: battery, apps: [], charging: charging).frame(width: 320)
    }

    @Test(arguments: [true, false])
    func panelHeldAtTheLimit(dark: Bool) {
        let state = ChargingPanelState(
            settings: limitOn,
            capabilities: both,
            activity: .holding(limit: 80),
            isHelperReady: true
        )
        var above = held
        above.charge = 0.86
        snapshotPanel(panel(above, charging: state), name: "charging-held", dark: dark)
    }

    @Test(arguments: [true, false])
    func panelWaitingWithTopUpProtection(dark: Bool) {
        var settings = limitOn
        settings.isSailingEnabled = true
        let state = ChargingPanelState(
            settings: settings,
            capabilities: both,
            activity: .sailing(resume: 70),
            isHelperReady: true
        )
        var below = held
        below.charge = 0.76
        snapshotPanel(panel(below, charging: state), name: "charging-waiting", dark: dark)
    }

    @Test(arguments: [true, false])
    func panelWhenMacOSWillFinishLater(dark: Bool) {
        let state = ChargingPanelState(settings: ChargingSettings(), capabilities: both, isHelperReady: true)
        var waiting = held
        waiting.notChargingReason = ChargeStatus.limitHoldBit
        snapshotPanel(panel(waiting, charging: state), name: "charging-system-hold", dark: dark)
    }

    @Test(arguments: [true, false])
    func panelWithoutTheHelper(dark: Bool) {
        let state = ChargingPanelState(settings: ChargingSettings(), capabilities: adapterOnly, isHelperReady: false)
        var limited = held
        limited.notChargingReason = ChargeStatus.limitHoldBit
        snapshotPanel(panel(limited, charging: state), name: "charging-no-helper", dark: dark)
    }

    private func form(
        _ sections: ChargingSettingsSections,
        height: CGFloat,
        name: String,
        dark: Bool,
        testName: String = #function
    ) {
        let scheme: ColorScheme = dark ? .dark : .light
        let view = Form { sections }
            .formStyle(.grouped)
            .environment(\.locale, Locale(identifier: "en_US"))
            .environment(\.colorScheme, scheme)
            .background(dark ? Color(white: 0.12) : Color(white: 0.95))
        let host = NSHostingView(rootView: view)
        host.frame = CGRect(x: 0, y: 0, width: 600, height: height)
        host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let record = ProcessInfo.processInfo.environment["GW_RECORD_SNAPSHOTS"] != nil
        withSnapshotTesting(record: record ? .all : .missing) {
            assertSnapshot(
                of: host,
                as: .image(precision: 0.98),
                named: name + (dark ? "-dark" : "-light"),
                testName: testName
            )
        }
    }

    @Test(arguments: [true, false])
    func settingsOnThisMac(dark: Bool) {
        var settings = limitOn
        settings.limit = 90
        settings.isSailingEnabled = true
        settings.isHeatProtectionEnabled = true
        let sections = ChargingSettingsSections(
            settings: settings,
            capabilities: adapterOnly,
            helperState: .installed,
            status: .heldBySystem(limit: 80)
        )
        form(sections, height: 1180, name: "settings-adapter-only", dark: dark)
    }

    @Test(arguments: [true, false])
    func settingsBeforeTheHelper(dark: Bool) {
        let sections = ChargingSettingsSections(
            settings: ChargingSettings(),
            capabilities: both,
            helperState: .notInstalled,
            status: .charging
        )
        form(sections, height: 1080, name: "settings-no-helper", dark: dark)
    }

    @Test(arguments: [true, false])
    func settingsOnAMacWithoutSwitches(dark: Bool) {
        let sections = ChargingSettingsSections(
            settings: ChargingSettings(),
            capabilities: .none,
            helperState: .installed
        )
        form(sections, height: 120, name: "settings-unsupported", dark: dark)
    }
}

struct ChargeStatusTextTests {
    @Test func everyReasonReadsAsASentence() {
        #expect(ChargeStatus.heldAtLimit(80).caption == "Charging paused at 80%")
        #expect(ChargeStatus.sailing(resume: 75).caption == "Waiting until 75% — top-up protection")
        #expect(ChargeStatus.systemWillFinishLater.caption == "Charging on hold — macOS will finish charging later")
        #expect(ChargeStatus.heldBySystem(limit: 80).caption == "macOS holds the charge at 80%")
        #expect(ChargeStatus.toppingUp.caption == "Topping up to 100%")
        #expect(ChargeStatus.discharging(limit: 80).caption == "Running on battery down to 80%")
        #expect(ChargeStatus.full.settingsText == "Charged")
    }
}
