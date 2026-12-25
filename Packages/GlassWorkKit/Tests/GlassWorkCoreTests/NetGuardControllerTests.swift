import Foundation
@testable import GlassWorkCore
import NetGuardCore
import Testing

@MainActor
struct NetGuardSettingsStoreTests {
    private func temporaryURL() -> URL {
        FileManager.default.temporaryDirectory
            .appending(path: "netguard-\(UUID().uuidString)/netguard.json")
    }

    @Test func missingFileMeansFirstLaunchWithDefaults() {
        let store = NetGuardSettingsStore(url: temporaryURL())

        #expect(store.isFirstLaunch)
        #expect(store.settings == GuardSettings())
    }

    @Test func changesAreSavedAndReadBack() {
        let url = temporaryURL()
        let store = NetGuardSettingsStore(url: url)
        store.update {
            $0.allowedCountries = ["DE"]
            $0.mode = .allowOnlyListed
        }

        let reopened = NetGuardSettingsStore(url: url)
        #expect(!reopened.isFirstLaunch)
        #expect(reopened.settings.allowedCountries == ["DE"])
        #expect(reopened.settings.mode == .allowOnlyListed)
    }

    @Test func garbageKeepsProtectionOnAndPaused() throws {
        let url = temporaryURL()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: url)

        let store = NetGuardSettingsStore(url: url)
        #expect(store.settings.unreadable)
        #expect(!store.isFirstLaunch)
        // The broken file is left alone until the user resets it.
        #expect(try Data(contentsOf: url) == Data("not json".utf8))
        store.update { $0.allowedCountries = ["DE"] }
        #expect(store.settings.unreadable)
        #expect(try Data(contentsOf: url) == Data("not json".utf8))
        store.update(replacingDamaged: true) { $0 = GuardSettings() }
        #expect(!store.settings.unreadable)
        #expect(!NetGuardSettingsStore(url: url).settings.unreadable)
    }

    /// Changing an interval must not save the stand-ins for the protected fields.
    @Test(arguments: [
        #"{"protectionEnabled":true,"allowedCountries":["DE"],"mode":"everything","rulesText":""}"#,
        #"{"protectionEnabled":true,"allowedCountries":["DE"],"mode":"blockListed"}"#,
    ])
    func ordinaryEditsKeepADamagedFile(json: String) throws {
        let url = temporaryURL()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(json.utf8).write(to: url)
        let store = NetGuardSettingsStore(url: url)
        store.update { $0.intervalAllowed = 60 }
        store.update { $0.protectionEnabled = false }
        #expect(store.settings.unreadable && store.settings.protectionEnabled)
        #expect(try Data(contentsOf: url) == Data(json.utf8))
        #expect(NetGuardSettingsStore(url: url).settings.unreadable)
    }

    @Test func unreadableFileIsNotOff() throws {
        let url = temporaryURL()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: url.path(percentEncoded: false))
        defer {
            try? FileManager.default.setAttributes(
                [.posixPermissions: 0o600], ofItemAtPath: url.path(percentEncoded: false)
            )
        }

        #expect(NetGuardSettingsStore(url: url).settings.unreadable)
    }

    @Test func fileIsPrivate() throws {
        let url = temporaryURL()
        NetGuardSettingsStore(url: url).update { $0.allowedCountries = ["DE"] }
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false))
        #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o600)
    }

    @Test func anUnchangedEditDoesNotWrite() {
        let url = temporaryURL()
        let store = NetGuardSettingsStore(url: url)
        store.update { _ in }

        #expect(!FileManager.default.fileExists(atPath: url.path(percentEncoded: false)))
    }
}

struct NetGuardDisplayTests {
    @Test func filterProblemOutranksTheGuardState() {
        #expect(NetGuardDisplay(state: .allowed, filterIssue: .notInstalled) == .unprotected(.notInstalled))
        #expect(
            NetGuardDisplay(state: .blocked(.countryNotAllowed), filterIssue: .notResponding)
                == .unprotected(.notResponding)
        )
    }

    @Test func protectionOffIgnoresTheFilter() {
        #expect(NetGuardDisplay(state: .off, filterIssue: .notInstalled) == .off)
    }

    @Test func blockedStateKeepsItsReason() {
        let display = NetGuardDisplay(state: .blocked(.tunnelLost), filterIssue: nil)

        #expect(display == .blocked(.tunnelLost))
        #expect(display.isBlocked)
    }

    @MainActor
    @Test func bundleHasNoNetworkProtection() {
        #expect(NetGuardController.makeIfAvailable() == nil)
    }
}

struct CountryCheckLaneTests {
    @Test func everyFamilyIsCheckedDirectlyAndTheProxyIsAdded() {
        let lanes = OverridableCountryChecker.lanes(families: [.ipv4, .ipv6], proxy: true, proxyOnlyNetwork: false)
        #expect(lanes.map(\.family) == [.ipv4, .ipv6, nil])
        let allRequired = lanes.allSatisfy(\.required)
        #expect(allRequired)
        let plain = OverridableCountryChecker.lanes(families: [.ipv4], proxy: false, proxyOnlyNetwork: true)
        #expect(plain.map(\.family) == [.ipv4] && plain[0].required)
    }

    @Test func aDeclaredProxyOnlyNetworkMakesDirectLanesOptional() {
        let lanes = OverridableCountryChecker.lanes(families: [.ipv4], proxy: true, proxyOnlyNetwork: true)
        #expect(lanes.map(\.required) == [false, true])
    }

    @Test func unknownFamiliesAndNoProxyMeanNoLanes() {
        #expect(OverridableCountryChecker.lanes(families: [], proxy: false, proxyOnlyNetwork: false).isEmpty)
    }

    /// Before the first path update the families are unknown: the proxy lane alone must not decide.
    @Test func unknownFamiliesGiveNoLanesEvenWithAProxy() {
        #expect(OverridableCountryChecker.lanes(families: nil, proxy: true, proxyOnlyNetwork: false).isEmpty)
        #expect(OverridableCountryChecker.lanes(families: nil, proxy: true, proxyOnlyNetwork: true).isEmpty)
    }
}

@MainActor
struct NetGuardSessionTests {
    @Test func pauseIsTransientAndCancelTurnsProtectionOn() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let names = try #require(XPCNames(
            teamIdentifier: "ABCDEFGHIJ",
            teamPrefix: "ABCDEFGHIJ.",
            appIdentifier: "io.example.test",
            appGroup: "ABCDEFGHIJ.io.example.test"
        ))
        let store = NetGuardSettingsStore(url: directory.appending(path: "netguard.json"))
        store.update { $0.protectionEnabled = true }
        let controller = NetGuardController(
            names: names,
            store: store,
            siteLists: SiteListStore(directory: directory.appending(path: "lists"))
        )
        controller.pingReceived(FilterVersion.pingReply(revision: 0, version: FilterVersion.of(.main)))
        let end = Date().addingTimeInterval(60)
        var changes = 0
        controller.onSessionChange = { changes += 1 }
        controller.restore(.init(pauseEnds: end))
        controller.pingReceived(FilterVersion.pingReply(
            revision: 0, version: FilterVersion.of(.main), activePauseEnd: end, pauseRemaining: 60
        ))
        #expect(controller.sessionState.pauseEnds == end)
        #expect(!controller.settings.protectionEnabled)
        #expect(store.settings.protectionEnabled)
        #expect(changes == 2)
        controller.resumeProtection()
        #expect(controller.sessionState.pauseEnds == nil)
        #expect(controller.settings.protectionEnabled)
        controller.restore(.init(pauseEnds: Date().addingTimeInterval(-1)))
        #expect(controller.sessionState.pauseEnds == nil)
        #expect(controller.settings.protectionEnabled)
    }

    /// While paused the shown settings say protection is off; an advanced control must not save that.
    @Test func advancedEditDuringAPauseKeepsProtectionStored() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let names = try #require(XPCNames(
            teamIdentifier: "ABCDEFGHIJ",
            teamPrefix: "ABCDEFGHIJ.",
            appIdentifier: "io.example.test",
            appGroup: "ABCDEFGHIJ.io.example.test"
        ))
        let url = directory.appending(path: "netguard.json")
        let store = NetGuardSettingsStore(url: url)
        store.update { $0.allowedCountries = ["DE"] }
        let controller = NetGuardController(
            names: names,
            store: store,
            siteLists: SiteListStore(directory: directory.appending(path: "lists"))
        )
        controller.pingReceived(FilterVersion.pingReply(revision: 0, version: FilterVersion.of(.main)))
        let end = Date().addingTimeInterval(60)
        controller.restore(.init(pauseEnds: end))
        controller.pingReceived(FilterVersion.pingReply(
            revision: 0, version: FilterVersion.of(.main), activePauseEnd: end, pauseRemaining: 60
        ))
        var shown = controller.settings
        shown.intervalAllowed = 60
        controller.updateSettings { $0.applyAdvanced(from: shown) }
        let saved = NetGuardSettingsStore(url: url).settings
        #expect(saved.protectionEnabled && saved.intervalAllowed == 60)
        controller.resumeProtection()
    }

    /// An extension that ignores a pause's end would keep blocking, so none is shown or started before the
    /// running one confirms; a saved pause also needs confirmation that it is still active.
    @Test func pauseWaitsForTheFilterToConfirmDeadlines() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let names = try #require(XPCNames(
            teamIdentifier: "ABCDEFGHIJ",
            teamPrefix: "ABCDEFGHIJ.",
            appIdentifier: "io.example.test",
            appGroup: "ABCDEFGHIJ.io.example.test"
        ))
        let store = NetGuardSettingsStore(url: directory.appending(path: "netguard.json"))
        store.update { $0.allowedCountries = ["DE"] }
        let controller = NetGuardController(
            names: names,
            store: store,
            siteLists: SiteListStore(directory: directory.appending(path: "lists"))
        )
        let end = Date().addingTimeInterval(60)
        controller.pauseProtection(until: end)
        #expect(!controller.isProtectionPaused && controller.sessionState.pauseEnds == nil)
        controller.restore(.init(pauseEnds: end))
        #expect(!controller.isProtectionPaused && controller.settings.protectionEnabled)
        #expect(controller.sessionState.pauseEnds == end)
        controller.pingReceived("NetGuardFilter superseded connection")
        #expect(!controller.isProtectionPaused)
        controller.pingReceived(FilterVersion.pingReply(
            revision: 0, version: FilterVersion.of(.main), activePauseEnd: end, pauseRemaining: 60
        ))
        #expect(controller.filterSupportsPause && controller.pauseEnds == end)
        controller.resumeProtection()
        #expect(controller.sessionState.pauseEnds == nil)
    }

    @Test func aResetThatCannotBeWrittenKeepsTheFileDamaged() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let path = directory.path(percentEncoded: false)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: path)
            try? FileManager.default.removeItem(at: directory)
        }
        let url = directory.appending(path: "netguard.json")
        try Data("not json".utf8).write(to: url)
        let store = NetGuardSettingsStore(url: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: path)

        store.update(replacingDamaged: true) { $0 = GuardSettings() }
        #expect(store.settings.unreadable && store.saveError != nil)
        #expect(try Data(contentsOf: url) == Data("not json".utf8))

        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: path)
        store.update(replacingDamaged: true) { $0 = GuardSettings() }
        #expect(!store.settings.unreadable && store.saveError == nil)
        #expect(NetGuardSettingsStore(url: url).settings == GuardSettings())
    }

    @Test func unknownKeysBesideTheParserCaseSurviveASave() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "netguard-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: url) }
        var initial = GuardSettings()
        let address = try #require(URL(string: "https://example.com/country"))
        initial.sources = [IPSource(url: address, parser: .jsonField("country"))]
        var object = try #require(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(initial)) as? [String: Any]
        )
        var sources = try #require(object["sources"] as? [[String: Any]])
        sources[0]["parser"] = ["jsonField": ["_0": "country"], "future": 1]
        object["sources"] = sources
        try JSONSerialization.data(withJSONObject: object).write(to: url)

        let store = NetGuardSettingsStore(url: url)
        #expect(store.settings.sources == initial.sources)
        for parser in [IPSource.Parser.jsonField("country"), .plainText] {
            store.update {
                $0.intervalAllowed += 1
                $0.sources[0].parser = parser
            }
            let saved = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
            let written = try #require((saved["sources"] as? [[String: Any]])?.first?["parser"] as? [String: Any])
            #expect(written["future"] as? Int == 1)
            #expect(NetGuardSettingsStore(url: url).settings.sources == store.settings.sources)
        }
    }

    @Test func confirmedResetReplacesADamagedFile() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appending(path: "netguard.json")
        try Data("not json".utf8).write(to: url)
        let names = try #require(XPCNames(
            teamIdentifier: "ABCDEFGHIJ",
            teamPrefix: "ABCDEFGHIJ.",
            appIdentifier: "io.example.test",
            appGroup: "ABCDEFGHIJ.io.example.test"
        ))
        let controller = NetGuardController(
            names: names,
            store: NetGuardSettingsStore(url: url),
            siteLists: SiteListStore(directory: directory.appending(path: "lists"))
        )
        controller.setProtectionEnabled(false)
        #expect(controller.settings.unreadable)
        controller.resetSettings()
        #expect(controller.settings == GuardSettings())
        #expect(NetGuardSettingsStore(url: url).settings == GuardSettings())
    }

    @Test func unknownKeysInsideTheSameParserSurviveASave() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "netguard-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: url) }
        var initial = GuardSettings()
        let address = try #require(URL(string: "https://example.com/country"))
        initial.sources = [IPSource(url: address, parser: .jsonField("country"))]
        var object = try #require(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(initial)) as? [String: Any]
        )
        var sources = try #require(object["sources"] as? [[String: Any]])
        sources[0]["parser"] = ["jsonField": ["_0": "country", "future": 1]]
        object["sources"] = sources
        try JSONSerialization.data(withJSONObject: object).write(to: url)

        let store = NetGuardSettingsStore(url: url)
        #expect(store.settings.sources == initial.sources)
        store.update { $0.intervalAllowed = 60 }
        let saved = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let parser = try #require((saved["sources"] as? [[String: Any]])?.first?["parser"] as? [String: Any])
        #expect((parser["jsonField"] as? [String: Any])?["future"] as? Int == 1)
        #expect(NetGuardSettingsStore(url: url).settings.sources == initial.sources)
    }

    /// Changing how a source is read must not leave two parsers in the file, which would not decode.
    @Test func savedSourceParserReplacesTheOldOne() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "netguard-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let store = NetGuardSettingsStore(url: url)
        let address = try #require(URL(string: "https://example.com/country"))
        store.update { $0.sources = [IPSource(url: address, parser: .jsonField("country"))] }
        store.update { $0.sources = [IPSource(url: address, parser: .plainText)] }
        #expect(NetGuardSettingsStore(url: url).settings.sources == [IPSource(url: address, parser: .plainText)])
    }
}
