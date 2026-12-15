import Foundation
@testable import NetGuardCore
import Security
import Testing

struct XPCNamesTests {
    @Test func usesSelectedTeamBundleIdentifierAndGroup() throws {
        for team in ["ABCDEFGHIJ", "0123456789"] {
            let names = try #require(XPCNames(
                teamIdentifier: team,
                teamPrefix: "\(team).",
                appIdentifier: "com.example.MyApp",
                appGroup: "\(team).com.example.myapp"
            ))
            #expect(names.filterIdentifier == "com.example.MyApp.filter")
            #expect(names.machService == "\(team).com.example.myapp.netguard")
            #expect(names.machService.hasPrefix(names.appGroup))
            for (requirement, identifier) in [
                (names.appRequirement, names.appIdentifier),
                (names.filterRequirement, names.filterIdentifier),
            ] {
                #expect(requirement ==
                    "anchor apple generic and certificate leaf[subject.OU] = \"\(team)\" and identifier \"\(identifier)\"")
                var parsed: SecRequirement?
                #expect(SecRequirementCreateWithString(requirement as CFString, [], &parsed) == errSecSuccess)
                #expect(parsed != nil)
            }
        }
    }

    @Test func appIDPrefixCanDifferFromTeamID() throws {
        let names = try #require(XPCNames(
            teamIdentifier: "ABCDEFGHIJ",
            teamPrefix: "0123456789.",
            appIdentifier: "com.example.App",
            appGroup: "0123456789.com.example.app"
        ))
        #expect(names.machService == "0123456789.com.example.app.netguard")
        #expect(names.appRequirement.contains("subject.OU] = \"ABCDEFGHIJ\""))
    }

    @Test func rejectsMissingUnexpandedAndUnsafeSettings() {
        let group = "ABCDEFGHIJ.com.example.app"
        for team in ["", "$(DEVELOPMENT_TEAM)", "short", "abcdefghij", "ABCDEFGHI\""] {
            #expect(XPCNames(
                teamIdentifier: team,
                teamPrefix: "ABCDEFGHIJ.",
                appIdentifier: "com.example.App",
                appGroup: group
            ) == nil)
        }
        for prefix in ["", "$(TeamIdentifierPrefix)", "ABCDEFGHIJ", "ABCDEFGHIJ.."] {
            #expect(XPCNames(
                teamIdentifier: "ABCDEFGHIJ",
                teamPrefix: prefix,
                appIdentifier: "com.example.App",
                appGroup: group
            ) == nil)
        }
        for identifier in [
            "",
            "$(PRODUCT_BUNDLE_IDENTIFIER)",
            "com..App",
            ".com.App",
            "com.App.",
            "com.App\" or true",
            "com.My App",
        ] {
            #expect(XPCNames(
                teamIdentifier: "ABCDEFGHIJ",
                teamPrefix: "ABCDEFGHIJ.",
                appIdentifier: identifier,
                appGroup: group
            ) == nil)
        }
        for badGroup in ["", "$(APP_GROUP_ID)", "0123456789.com.example.app", "ABCDEFGHIJ.", "ABCDEFGHIJ.app\" or"] {
            #expect(XPCNames(
                teamIdentifier: "ABCDEFGHIJ",
                teamPrefix: "ABCDEFGHIJ.",
                appIdentifier: "com.example.App",
                appGroup: badGroup
            ) == nil)
        }
    }
}

struct FilterVersionTests {
    @Test func pingCarriesVersion() {
        let reply = FilterVersion.pingReply(revision: 4, version: "1.4 (37)")
        #expect(FilterVersion.version(inPing: reply) == "1.4 (37)")
        #expect(!FilterVersion.needsActivation(pingReply: reply, appVersion: "1.4 (37)"))
        #expect(FilterVersion.needsActivation(pingReply: reply, appVersion: "1.5 (38)"))
    }

    @Test func oldExtensionWithoutVersionNeedsActivation() {
        #expect(FilterVersion.needsActivation(pingReply: "NetGuardFilter revision 12", appVersion: "1.4 (37)"))
    }

    @Test func supersededReplySaysNothing() {
        #expect(!FilterVersion.needsActivation(pingReply: "NetGuardFilter superseded connection", appVersion: "1"))
    }
}
