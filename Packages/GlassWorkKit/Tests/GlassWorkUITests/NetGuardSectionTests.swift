import GlassWorkCore
@testable import GlassWorkUI
import NetGuardCore
import SwiftUI
import Testing

/// Network protection in the VPN panel. Pixel snapshots run locally only.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct NetGuardSectionSnapshotTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func model(_ display: NetGuardDisplay, country: String? = "DE") -> NetGuardPanelModel {
        var settings = GuardSettings()
        settings.allowedCountries = ["DE", "NL"]
        return NetGuardPanelModel(
            display: display,
            settings: settings,
            country: country,
            address: "203.0.113.7",
            lastCheckAt: now.addingTimeInterval(-12),
            blockedSince: now.addingTimeInterval(-100)
        )
    }

    private func draw(_ model: NetGuardPanelModel, name: String, dark: Bool, testName: String = #function) {
        snapshotPanel(
            NetGuardSection(model: model, now: now).padding(14).frame(width: 340),
            name: name,
            dark: dark,
            testName: testName
        )
    }

    @Test(arguments: [true, false])
    func allowed(dark: Bool) {
        draw(model(.allowed), name: "netguard-allowed", dark: dark)
    }

    @Test(arguments: [true, false])
    func blocked(dark: Bool) {
        draw(model(.blocked(.countryNotAllowed), country: "RU"), name: "netguard-blocked", dark: dark)
    }

    @Test(arguments: [true, false])
    func notInstalled(dark: Bool) {
        draw(model(.unprotected(.notInstalled)), name: "netguard-not-installed", dark: dark)
    }

    /// The sources disagree and IPv6 reached none of them: both are named under the state.
    @Test(arguments: [true, false])
    func unknownCountry(dark: Bool) {
        var unknown = model(.blocked(.countryUnknown), country: nil)
        unknown.disagreeingCountries = ["DE", "NL"]
        unknown.unreachable = [.ipv6]
        draw(unknown, name: "netguard-unknown", dark: dark)
    }

    @Test(arguments: [true, false])
    func temporarilyPaused(dark: Bool) {
        var paused = model(.off)
        paused.settings.protectionEnabled = false
        paused.pauseEnds = now.addingTimeInterval(900)
        draw(paused, name: "netguard-temporary-pause", dark: dark)
    }

    @Test func off() {
        var off = model(.off, country: nil)
        off.settings.allowedCountries = []
        off.settings.protectionEnabled = false
        draw(off, name: "netguard-off", dark: true)
    }
}

@MainActor
struct NetGuardTextTests {
    @Test func pausedTrafficTurnsTheVPNItemIntoARedCrossedShield() {
        let item = ItemContent.vpn(nil, netGuard: .blocked(.countryNotAllowed))

        #expect(item.symbol == "xmark.shield.fill")
        #expect(item.alert == Palette.red)
        #expect(!item.isHidden)
    }

    @Test func unprotectedFilterIsAnOrangeWarning() {
        let item = ItemContent.vpn(nil, netGuard: .unprotected(.notResponding))

        #expect(item.symbol == "exclamationmark.shield")
        #expect(item.alert == Palette.orange)
    }

    @Test func allowedTrafficKeepsTheVPNLook() {
        let connected = VPNReading(services: [], tunnels: [TunnelInterface(name: "utun4", address: "10.8.0.6")])
        let item = ItemContent.vpn(connected, netGuard: .allowed)

        #expect(item.symbol == "shield.fill")
        #expect(item.alert == Palette.green)
    }

    @Test func flagsComeFromCountryCodes() {
        #expect(NetGuardText.flag("de") == "🇩🇪")
        #expect(NetGuardText.flag("DEU").isEmpty)
        #expect(NetGuardText.flag("1A").isEmpty)
    }

    @Test func proxyTitleNamesTheEndpoint() {
        var settings = GuardSettings()
        settings.proxyWatch = ProxyEndpoint(host: "127.0.0.1", port: 1080)
        let title = NetGuardText.title(.blocked(.proxyDown), settings: settings)

        #expect(title.contains("127.0.0.1:1080"))
    }

    @Test func emptyCountryListAsksForCountries() {
        #expect(NetGuardText.title(.off, settings: GuardSettings()) == loc("Add allowed countries"))
    }

    @Test func ruleIssuesNameTheLine() throws {
        let issues = RuleSet.parse("domain:a.com\ngeoip:ru").issues
        let text = try NetGuardSettingsSection.issueText(#require(issues.first))

        #expect(text.contains("2"))
    }
}
