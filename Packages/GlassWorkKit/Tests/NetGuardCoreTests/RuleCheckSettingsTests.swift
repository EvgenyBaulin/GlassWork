import Foundation
@testable import NetGuardCore
import Testing

struct RuleCheckSettingsTests {
    @Test func defaultAndDamagedSettings() {
        for key in ["protectionEnabled", "allowedCountries", "mode", "rulesText"] {
            #expect(GuardSettings.decode(Data("{\"\(key)\":null}".utf8)).unreadable)
        }
        let settings = GuardSettings.decode(Data("""
        {"intervalAllowed":99999,"intervalBlocked":-1,"quickConfirmDelay":0,
         "goodChecksToUnblock":99,"freshnessSeconds":-1}
        """.utf8))
        #expect(settings.intervalAllowed == 300 && settings.intervalBlocked == 1)
        #expect(settings.quickConfirmDelay == 1 && settings.goodChecksToUnblock == 5 && settings.freshnessSeconds == 15)
    }

    @Test func selectedTimersAndConfirmationsDriveStateMachine() {
        var settings = GuardSettings()
        settings.allowedCountries = ["DE"]
        settings.intervalAllowed = 45
        settings.intervalBlocked = 9
        settings.quickConfirmDelay = 4
        settings.goodChecksToUnblock = 3
        var machine = GuardStateMachine(settings: settings)
        let now = Date(timeIntervalSince1970: 1000)
        #expect(machine.handle(.started, now: now) == [.checkNow])
        #expect(machine.handle(.checkCompleted(country: "DE"), now: now) == [.scheduleCheck(after: .seconds(45))])
        #expect(machine.handle(.checkCompleted(country: "US"), now: now) == [.scheduleCheck(after: .seconds(9))])
        #expect(machine.trafficBlocked)
        for _ in 0 ..< 2 {
            #expect(machine.handle(.checkCompleted(country: "DE"), now: now) == [.scheduleCheck(after: .seconds(4))])
            #expect(machine.trafficBlocked)
        }
        #expect(machine.handle(.checkCompleted(country: "DE"), now: now) == [.scheduleCheck(after: .seconds(45))])
        #expect(!machine.trafficBlocked)
        var damaged = settings
        damaged.unreadable = true
        _ = machine.handle(.settingsChanged(damaged), now: now)
        _ = machine.handle(.checkCompleted(country: "DE"), now: now)
        #expect(machine.trafficBlocked)
    }

    @Test(arguments: ["full:example.com", "domain:example.com", "keyword:example", "regexp:^example\\.com$"])
    func matcherExplainsEachRule(rule: String) {
        var settings = GuardSettings()
        settings.rulesText = rule
        let result = RuleCheck(host: "EXAMPLE.COM.", settings: settings)
        #expect(result.matchedRule != nil && result.pausesWhenCountryIsWrong)
        settings.mode = .allowOnlyListed
        #expect(!RuleCheck(host: "example.com", settings: settings).pausesWhenCountryIsWrong)
    }

    @Test func exactSubdomainListsAndInvalidInput() {
        var settings = GuardSettings()
        settings.rulesText = "full:example.com"
        #expect(RuleCheck(host: "sub.example.com", settings: settings).matchedRule == nil)
        settings.rulesText = "domain:example.com"
        #expect(RuleCheck(host: "sub.example.com", settings: settings).matchedRule != nil)
        #expect(RuleCheck(host: "notexample.com", settings: settings).matchedRule == nil)
        settings.rulesText = "geosite:example"
        #expect(RuleCheck(host: "example.com", settings: settings).hasIncompleteRules)
        let check = RuleCheck(
            host: "example.com",
            settings: settings,
            lists: ["geosite:example": ["domain:example.com"]]
        )
        #expect(check.matchedRule == "domain:example.com" && !check.hasIncompleteRules)
        #expect(RuleCheck(host: "https://example.com", settings: settings).host == nil)
        settings.rulesText = "regexp:["
        #expect(RuleCheck(host: "example.com", settings: settings).hasIncompleteRules)
    }

    @Test func listNotDownloadedOrPartialIsIncomplete() {
        var settings = GuardSettings()
        settings.rulesText = "geosite:example"
        #expect(RuleCheck(host: "example.com", settings: settings, lists: ["geosite:example": []]).hasIncompleteRules)
        let partial = RuleCheck(
            host: "example.com", settings: settings,
            lists: ["geosite:example": ["domain:example.com"]], listProblems: true
        )
        #expect(partial.hasIncompleteRules && partial.matchedRule != nil)
    }

    /// The filter pauses everything with a damaged file, so the preview must not promise otherwise.
    @Test(arguments: ["example.com", "other.org", ""])
    func unreadableSettingsNeverPreviewAsAllowed(host: String) {
        let result = RuleCheck(host: host, settings: .unreadableFile)
        #expect(result.pausesWhenCountryIsWrong && result.hasIncompleteRules && result.matchedRule == nil)
    }

    /// A damaged critical field fails closed even next to advanced values that need clamping.
    @Test(arguments: [
        #"{"protectionEnabled":"no"}"#, #"{"allowedCountries":"DE"}"#, #"{"mode":"off"}"#, #"{"rulesText":5}"#,
    ])
    func damagedCriticalFieldsBlockTraffic(json: String) {
        let text = json.dropLast() + #","intervalAllowed":100000,"freshnessSeconds":null,"sources":"bad"}"#
        let settings = GuardSettings.decode(Data(String(text).utf8))
        #expect(settings.unreadable && GuardStateMachine.isEnabled(settings))
        var machine = GuardStateMachine(settings: settings)
        let now = Date(timeIntervalSince1970: 1000)
        _ = machine.handle(.started, now: now)
        #expect(machine.trafficBlocked)
        let snapshot = machine.snapshot(revision: 1, exemptHosts: [])
        #expect(snapshot.blocked && snapshot.mode == .allowOnlyListed && snapshot.rules.isEmpty)
    }

    /// A stored file without a protected field is damaged: a default in its place would open traffic.
    @Test(arguments: ["protectionEnabled", "allowedCountries", "mode", "rulesText"])
    func missingCriticalFieldFailsClosed(key: String) throws {
        var stored = GuardSettings()
        stored.allowedCountries = ["DE"]
        stored.rulesText = "domain:example.com"
        let encoded = try JSONEncoder().encode(stored)
        var object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object[key] = nil
        let settings = try GuardSettings.decode(JSONSerialization.data(withJSONObject: object))
        #expect(settings.unreadable && GuardStateMachine.isEnabled(settings))
        var machine = GuardStateMachine(settings: settings)
        let now = Date(timeIntervalSince1970: 1000)
        _ = machine.handle(.started, now: now)
        let snapshot = machine.snapshot(revision: 1, exemptHosts: [])
        #expect(snapshot.blocked && snapshot.mode == .allowOnlyListed && snapshot.rules.isEmpty)
    }

    @Test func savedDefaultsHaveEveryCriticalField() throws {
        let settings = try GuardSettings.decode(JSONEncoder().encode(GuardSettings()))
        #expect(!settings.unreadable && settings == GuardSettings())
    }

    @Test func advancedEditsTouchNothingElse() {
        var stored = GuardSettings()
        stored.allowedCountries = ["DE"]
        stored.rulesText = "domain:example.com"
        var edited = stored
        edited.protectionEnabled = false
        edited.allowedCountries = []
        edited.rulesText = ""
        edited.mode = .allowOnlyListed
        edited.intervalAllowed = 60
        edited.freshnessSeconds = nil
        var expected = stored
        expected.intervalAllowed = 60
        expected.freshnessSeconds = nil
        stored.applyAdvanced(from: edited)
        #expect(stored == expected)
    }
}
