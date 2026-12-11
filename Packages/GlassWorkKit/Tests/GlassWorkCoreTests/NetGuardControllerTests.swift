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

    @Test func garbageFallsBackToDefaults() throws {
        let url = temporaryURL()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: url)

        #expect(NetGuardSettingsStore(url: url).settings == GuardSettings())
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
