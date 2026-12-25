import Foundation
@testable import GlassWorkCore
import NetGuardCore
import Testing

@MainActor
struct NetGuardSecurityRegressionTests {
    private func controller(in directory: URL) throws -> NetGuardController {
        let names = try #require(XPCNames(
            teamIdentifier: "ABCDEFGHIJ", teamPrefix: "ABCDEFGHIJ.",
            appIdentifier: "io.example.test", appGroup: "ABCDEFGHIJ.io.example.test"
        ))
        let store = NetGuardSettingsStore(url: directory.appending(path: "netguard.json"))
        store.update { $0.allowedCountries = ["DE"] }
        let controller = NetGuardController(
            names: names, store: store,
            siteLists: SiteListStore(directory: directory.appending(path: "lists"))
        )
        // No routable families: checks return unknown without using the network.
        controller.checker.setFamilies([])
        return controller
    }

    @Test func switchingLoadedListsNeverPublishesAnEmptyAllowOnlyPolicy() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let lists = directory.appending(path: "lists")
        try FileManager.default.createDirectory(at: lists, withIntermediateDirectories: true)
        try Data("a.test".utf8).write(to: lists.appending(path: "a.txt"))
        try Data("b.test".utf8).write(to: lists.appending(path: "b.txt"))
        let controller = try controller(in: directory)
        controller.updateSettings { $0.rulesText = "geosite:a" }
        controller.coordinator.handle(.started)
        #expect(await controller.coordinator.checkNow())
        for name in ["b", "a"] {
            let revision = try #require(controller.coordinator.lastSnapshot).revision
            controller.updateSettings { $0.rulesText = "geosite:\(name)" }
            let snapshot = try #require(controller.coordinator.lastSnapshot)
            // An intermediate snapshot would consume an extra revision even if the last one is correct.
            #expect(snapshot.revision == revision + 1)
            #expect(snapshot.mode == .blockListed)
            #expect(snapshot.rules == ["domain:\(name).test"])
        }
    }

    @Test(arguments: ["none", "legacy", "different", "unreachable"])
    func savedPauseNeedsFreshConfirmationOfTheSameLivePause(status: String) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let controller = try controller(in: directory)
        controller.coordinator.handle(.started)
        #expect(await controller.coordinator.checkNow())
        let end = Date().addingTimeInterval(60)
        // A previous capability reply must not authorize restoration.
        controller.pingReceived(FilterVersion.pingReply(
            revision: 1, version: FilterVersion.of(.main), activePauseEnd: end
        ))
        controller.restore(.init(pauseEnds: end))
        #expect(!controller.isProtectionPaused && controller.settings.protectionEnabled)
        let count = controller.coordinator.history.count
        switch status {
        case "unreachable":
            // No XPC link is started. Exercise the actual no-response timeout.
            try await Task.sleep(for: .milliseconds(5200))
        case "legacy":
            controller.pingReceived("NetGuardFilter revision 1 pause-deadline version \(FilterVersion.of(.main))")
        default:
            controller.pingReceived(FilterVersion.pingReply(
                revision: 1, version: FilterVersion.of(.main),
                activePauseEnd: status == "different" ? end.addingTimeInterval(30) : nil
            ))
        }
        #expect(controller.sessionState.pauseEnds == nil)
        #expect(!controller.isProtectionPaused && controller.settings.protectionEnabled)
        #expect(controller.coordinator.state != .off)
        // The rejected restore schedules a new country check even if one had already completed.
        for _ in 0 ..< 1000 {
            if controller.coordinator.history.count > count { break }
            await Task.yield()
        }
        #expect(controller.coordinator.history.count > count)
        controller.pauseProtection(until: nil)
    }
}
