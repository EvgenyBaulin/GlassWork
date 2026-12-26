import GlassWorkCore
@testable import GlassWorkUI
import NetGuardCore
import SwiftUI
import Testing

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

    @Test func proxyTitleIsInPlainWords() {
        var settings = GuardSettings()
        settings.proxyWatch = ProxyEndpoint(host: "127.0.0.1", port: 1080)
        let title = NetGuardText.title(.blocked(.proxyDown), settings: settings)

        #expect(title == loc("The VPN app is not answering"))
    }

    @Test func emptyCountryListAsksForCountries() {
        #expect(NetGuardText.title(.off, settings: GuardSettings()) == loc("Add a country to turn protection on"))
    }

    @Test func ruleIssuesNameTheLine() throws {
        let issues = RuleSet.parse("domain:a.com\ngeoip:ru").issues
        let text = try NetGuardSettingsSection.issueText(#require(issues.first))

        #expect(text.contains("2"))
    }
}
