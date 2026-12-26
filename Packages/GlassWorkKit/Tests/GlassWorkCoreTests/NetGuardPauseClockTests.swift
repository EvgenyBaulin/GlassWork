import Foundation
@testable import GlassWorkCore
import NetGuardCore
import Testing

@MainActor
struct NetGuardPauseClockTests {
    private func makeController(countries: [String] = ["DE"]) throws -> (NetGuardController, URL) {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let names = try #require(XPCNames(
            teamIdentifier: "ABCDEFGHIJ",
            teamPrefix: "ABCDEFGHIJ.",
            appIdentifier: "io.example.test",
            appGroup: "ABCDEFGHIJ.io.example.test"
        ))
        let store = NetGuardSettingsStore(url: directory.appending(path: "netguard.json"))
        store.update { $0.allowedCountries = countries }
        let controller = NetGuardController(
            names: names,
            store: store,
            siteLists: SiteListStore(directory: directory.appending(path: "lists"))
        )
        controller.pingReceived(FilterVersion.pingReply(revision: 0, version: FilterVersion.of(.main)))
        return (controller, directory)
    }

    /// The filter ends a pause when the wall clock passes its end; the app must not keep showing it.
    @Test func aClockMovedPastTheEndEndsThePause() async throws {
        let (controller, directory) = try makeController()
        defer { try? FileManager.default.removeItem(at: directory) }
        controller.pauseProtection(until: Date().addingTimeInterval(1800))
        #expect(controller.isProtectionPaused)

        controller.now = { Date().addingTimeInterval(3600) }
        for _ in 0 ..< 200 where controller.isProtectionPaused {
            NotificationCenter.default.post(name: .NSSystemClockDidChange, object: nil)
            try await Task.sleep(for: .milliseconds(5))
        }

        #expect(!controller.isProtectionPaused && controller.pauseEnds == nil)
        #expect(controller.settings.protectionEnabled)
    }

    @Test func aReconnectAfterTheEndEndsThePause() throws {
        let (controller, directory) = try makeController()
        defer { try? FileManager.default.removeItem(at: directory) }
        controller.pauseProtection(until: Date().addingTimeInterval(1800))
        controller.now = { Date().addingTimeInterval(3600) }

        controller.pingReceived(FilterVersion.pingReply(revision: 0, version: FilterVersion.of(.main)))

        #expect(!controller.isProtectionPaused)
    }

    @Test func aClockChangeBeforeTheEndKeepsThePause() throws {
        let (controller, directory) = try makeController()
        defer { try? FileManager.default.removeItem(at: directory) }
        controller.pauseProtection(until: Date().addingTimeInterval(1800))
        controller.now = { Date().addingTimeInterval(60) }

        controller.expirePauseIfOver()

        #expect(controller.isProtectionPaused)
        controller.resumeProtection()
    }

    @Test func theFirstCountryTurnsOnAndRemovingTheLastOneEndsAPause() throws {
        let (controller, directory) = try makeController(countries: [])
        defer { try? FileManager.default.removeItem(at: directory) }
        #expect(!controller.settings.switchIsOn)

        #expect(controller.addCountry("DE"))
        #expect(controller.settings.switchIsOn)
        #expect(!controller.addCountry("NL"))
        controller.pauseProtection(until: Date().addingTimeInterval(600))
        controller.removeCountry("DE")
        #expect(controller.isProtectionPaused)
        controller.removeCountry("NL")

        #expect(!controller.isProtectionPaused && !controller.settings.switchIsOn)
    }

    /// Two settings editors: one adds a site, the other one, opened earlier and untouched, closes.
    @Test func closingAnUntouchedEditorKeepsTheOtherOnesSites() throws {
        let (controller, directory) = try makeController()
        defer { try? FileManager.default.removeItem(at: directory) }
        var page = RulesDraft(controller.settings.rulesText)
        controller.addRule("domain:sensitive.example")

        page.sync(saved: controller.settings.rulesText)

        #expect(!page.isEdited)
        #expect(controller.settings.rulesText == "domain:sensitive.example")
    }
}
