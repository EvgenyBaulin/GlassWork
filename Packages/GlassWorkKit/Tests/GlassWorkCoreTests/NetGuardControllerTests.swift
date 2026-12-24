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
        // The broken file is left alone until the user changes something.
        #expect(try Data(contentsOf: url) == Data("not json".utf8))
        store.update { $0.allowedCountries = ["DE"] }
        #expect(!store.settings.unreadable)
        #expect(!NetGuardSettingsStore(url: url).settings.unreadable)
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
        let end = Date().addingTimeInterval(60)
        var changes = 0
        controller.onSessionChange = { changes += 1 }
        controller.restore(.init(pauseEnds: end))
        #expect(controller.sessionState.pauseEnds == end)
        #expect(!controller.settings.protectionEnabled)
        #expect(store.settings.protectionEnabled)
        #expect(changes == 1)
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
        controller.restore(.init(pauseEnds: Date().addingTimeInterval(60)))
        var shown = controller.settings
        shown.intervalAllowed = 60
        controller.updateSettings { $0.applyAdvanced(from: shown) }
        let saved = NetGuardSettingsStore(url: url).settings
        #expect(saved.protectionEnabled && saved.intervalAllowed == 60)
        controller.resumeProtection()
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
