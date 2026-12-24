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
        let old = Data(#"""
        {"protectionEnabled": false, "allowedCountries": [], "mode": "blockListed",
         "rulesText": "domain:a.com", "futureKey": 1}
        """#.utf8)
        let settings = GuardSettings.decode(old)
        #expect(!settings.unreadable)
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
        let json = #"{"protectionEnabled":true,"allowedCountries":["DE"],"mode":"allowOnlyListed","rulesText":""}"#
        let settings = GuardSettings.decode(Data(json.utf8))
        #expect(!settings.unreadable)
        #expect(settings.allowedCountries == ["DE"])
        #expect(settings.mode == .allowOnlyListed)
        #expect(settings.freshnessSeconds == 60)
        #expect(settings.appAbsentPolicy == .block)
    }

    @Test func unknownPolicyFallsBackButUnknownModeIsUnreadable() {
        let lenient = GuardSettings.decode(Data(#"""
        {"protectionEnabled":true,"allowedCountries":["DE"],"mode":"blockListed","rulesText":"",
         "appAbsentPolicy":"bar"}
        """#.utf8))
        #expect(lenient.appAbsentPolicy == .block)
        #expect(lenient.allowedCountries == ["DE"])
        #expect(!lenient.unreadable)
        // The mode decides what is paused: a value that cannot be read must not silently become a default.
        let damaged = GuardSettings.decode(Data(#"{"allowedCountries":["DE"],"mode":"foo"}"#.utf8))
        #expect(damaged.unreadable)
    }

    @Test func garbageIsUnreadableNotOff() {
        let settings = GuardSettings.decode(Data("{".utf8))
        #expect(settings.unreadable)
        #expect(GuardStateMachine.isEnabled(settings))
    }

    @Test func undecodableCriticalFieldsAreUnreadable() {
        for json in [
            #"{"allowedCountries":"DE"}"#,
            #"{"protectionEnabled":"yes"}"#,
            #"{"rulesText":7}"#,
        ] {
            #expect(GuardSettings.decode(Data(json.utf8)).unreadable, "\(json)")
        }
        #expect(!GuardSettings.decode(Data(#"""
        {"protectionEnabled":true,"allowedCountries":[],"mode":"blockListed","rulesText":"","intervalAllowed":"x"}
        """#.utf8)).unreadable)
    }

    @Test func unreadableIsNotWrittenBack() throws {
        let data = try JSONEncoder().encode(GuardSettings.unreadableFile)
        #expect(!String(decoding: data, as: UTF8.self).contains("unreadable"))
        #expect(!GuardSettings.decode(data).unreadable)
    }

    @Test func oldSnapshotWithoutNewFieldsDecodes() throws {
        let json = #"{"revision":3,"enabled":true,"blocked":false,"mode":"blockListed","rules":["full:a.com"],"#
            + #""exemptHosts":[],"appAbsentPolicy":"block"}"#
        let snapshot = try JSONDecoder().decode(GuardSnapshot.self, from: Data(json.utf8))
        #expect(snapshot.schemaVersion == 1)
        #expect(snapshot.dnsResolvers.isEmpty)
        #expect(!snapshot.rulesHaveProblems)
        #expect(!snapshot.blocked)
        #expect(snapshot.mode == .blockListed)
    }

    @Test func unknownEnumInSnapshotFailsClosed() throws {
        for (key, value) in [("reason", "solarFlare"), ("mode", "everything"), ("appAbsentPolicy", "maybe")] {
            var object: [String: Any] = [
                "revision": 3, "enabled": false, "blocked": false, "mode": "blockListed", "rules": [String](),
                "exemptHosts": [String](), "appAbsentPolicy": "keepLast",
            ]
            object[key] = value
            let data = try JSONSerialization.data(withJSONObject: object)
            let snapshot = try JSONDecoder().decode(GuardSnapshot.self, from: data)
            #expect(snapshot.blocked && snapshot.enabled, "\(key)")
            #expect(snapshot.mode == .allowOnlyListed, "\(key)")
            #expect(snapshot.appAbsentPolicy == .block, "\(key)")
        }
    }

    @Test func unknownSnapshotKeepsNoExceptions() throws {
        // A newer snapshot listing a site: closing up must not turn its list into an allow-list.
        var snapshot = GuardSnapshot.unconfigured
        snapshot.rules = ["domain:listed.test"]
        snapshot.exemptHosts = ["check.test"]
        snapshot.dnsResolvers = ["203.0.113.53"]
        snapshot.schemaVersion = GuardSnapshot.currentSchema + 1
        let back = try JSONDecoder().decode(GuardSnapshot.self, from: JSONEncoder().encode(snapshot))
        #expect(back.rules.isEmpty && back.exemptHosts.isEmpty && back.dnsResolvers.isEmpty)
        let decider = FlowDecider(snapshot: back)
        let listed = FlowInfo(host: "www.listed.test", remoteIP: "203.0.113.5", remotePort: 443)
        #expect(decider.decide(listed, now: Date(), appLastSeen: Date()) == .drop)
    }

    @Test func newerSchemaFailsClosed() throws {
        var snapshot = GuardSnapshot.unconfigured
        snapshot.schemaVersion = GuardSnapshot.currentSchema + 1
        let back = try JSONDecoder().decode(GuardSnapshot.self, from: JSONEncoder().encode(snapshot))
        #expect(back.blocked)
        #expect(back.mode == .allowOnlyListed)
    }

    @Test func snapshotMissingRequiredFieldThrows() {
        let json = #"{"revision":3,"enabled":true,"mode":"blockListed","rules":[],"exemptHosts":[],"#
            + #""appAbsentPolicy":"block"}"#
        #expect(throws: (any Error).self) { try JSONDecoder().decode(GuardSnapshot.self, from: Data(json.utf8)) }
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
