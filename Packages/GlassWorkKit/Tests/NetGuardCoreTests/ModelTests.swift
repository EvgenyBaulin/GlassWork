import Foundation
@testable import NetGuardCore
import Testing

struct ModelTests {
    @Test func defaultsMatchDesign() {
        let settings = GuardSettings()
        #expect(settings.protectionEnabled == true)
        #expect(settings.allowedCountries == [])
        #expect(settings.mode == .blockListed)
        #expect(settings.rulesText == "")
        #expect(settings.intervalAllowed == 30)
        #expect(settings.intervalBlocked == 5)
        #expect(settings.quickConfirmDelay == 2)
        #expect(settings.badChecksToBlock == 2)
        #expect(settings.goodChecksToUnblock == 2)
        #expect(settings.strictMode == true)
        #expect(settings.blockWhenUnknown == true)
        #expect(settings.sources == IPSource.defaults)
        #expect(settings.hideIP == false)
        #expect(settings.tunnelWatch == true)
        #expect(settings.proxyWatch == nil)
        #expect(settings.freshnessSeconds == 60)
        #expect(settings.appAbsentPolicy == .block)
        #expect(settings.launchAtLogin == true)
        #expect(settings.listRefreshMinutes == 60)
    }

    @Test func oldFileWithoutListIntervalDecodesWithTheDefault() {
        let old = Data(#"{"protectionEnabled": false, "rulesText": "domain:a.com", "futureKey": 1}"#.utf8)
        let settings = GuardSettings.decode(old)
        #expect(settings.protectionEnabled == false)
        #expect(settings.rulesText == "domain:a.com")
        #expect(settings.listRefreshMinutes == 60)
    }

    @Test(arguments: GuardSettings.listRefreshChoices)
    func listIntervalRoundTrips(minutes: Int) throws {
        var settings = GuardSettings()
        settings.listRefreshMinutes = minutes
        #expect(try GuardSettings.decode(JSONEncoder().encode(settings)).listRefreshMinutes == minutes)
    }

    @Test func unknownListIntervalFallsBackToTheDefault() {
        let data = Data(#"{"listRefreshMinutes": 7}"#.utf8)
        #expect(GuardSettings.decode(data).listRefreshMinutes == 60)
    }

    @Test func roundTrip() throws {
        var settings = GuardSettings()
        settings.allowedCountries = ["DE", "NL"]
        settings.mode = .allowOnlyListed
        settings.proxyWatch = ProxyEndpoint(host: "127.0.0.1", port: 1080)
        settings.appAbsentPolicy = .keepLast
        let back = try GuardSettings.decode(JSONEncoder().encode(settings))
        #expect(back == settings)
    }

    @Test func roundTripPreservesDisabledFreshness() throws {
        var settings = GuardSettings()
        settings.freshnessSeconds = nil
        let back = try GuardSettings.decode(JSONEncoder().encode(settings))
        #expect(back.freshnessSeconds == nil)
        #expect(back == settings)
    }

    @Test func missingKeysUseDefaults() {
        let json = #"{"allowedCountries":["DE"],"mode":"allowOnlyListed"}"#
        let settings = GuardSettings.decode(Data(json.utf8))
        #expect(settings.allowedCountries == ["DE"])
        #expect(settings.mode == .allowOnlyListed)
        #expect(settings.freshnessSeconds == 60)
        #expect(settings.appAbsentPolicy == .block)
    }

    @Test func unknownEnumValueFallsBack() {
        let json = #"{"allowedCountries":["DE"],"mode":"foo","appAbsentPolicy":"bar"}"#
        let settings = GuardSettings.decode(Data(json.utf8))
        #expect(settings.mode == .blockListed)
        #expect(settings.appAbsentPolicy == .block)
        #expect(settings.allowedCountries == ["DE"])
    }

    @Test func garbageGivesDefaults() {
        #expect(GuardSettings.decode(Data("{".utf8)) == GuardSettings())
    }

    @Test func defaultSourcesAreThree() {
        let hosts = IPSource.defaults.map(\.url.host)
        #expect(hosts == ["www.cloudflare.com", "ipinfo.io", "api.country.is"])
        let allSourcesEnabled = IPSource.defaults.allSatisfy(\.enabled)
        #expect(allSourcesEnabled)
        #expect(IPSource.defaults.map(\.parser) == [.cloudflareTrace, .plainText, .jsonField("country")])
    }

    @Test func snapshotRoundTrip() throws {
        let snap = GuardSnapshot(
            revision: 3,
            enabled: true,
            blocked: true,
            reason: .proxyDown,
            mode: .blockListed,
            rules: ["domain:a.com"],
            exemptHosts: ["x.com"],
            lastGoodCheckAt: Date(timeIntervalSince1970: 1000),
            freshnessSeconds: 60,
            appAbsentPolicy: .keepLast
        )
        let data = try JSONEncoder().encode(snap)
        let back = try JSONDecoder().decode(GuardSnapshot.self, from: data)
        #expect(back == snap)
    }
}
