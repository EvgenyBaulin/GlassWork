import CryptoKit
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
        let metadata = ["a", "b"].reduce(into: [String: SiteListStore.Meta]()) { result, name in
            let data = Data("\(name).test".utf8)
            result[name] = SiteListStore.Meta(
                checkedAt: Date(), byteSize: data.count,
                sha256: SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            )
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(metadata).write(to: lists.appending(path: "_meta.json"))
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

    @Test func restoredTimerUsesThirtySecondsDespiteWallClockShowingTwoMinutes() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let end = now.addingTimeInterval(120)
        let reply = FilterVersion.pingReply(
            revision: 1, version: "1.0 (37)", activePauseEnd: end, pauseRemaining: 30
        )
        let timerEnd = NetGuardController.restoredPauseEnd(
            pending: end, activeEnd: FilterVersion.activePauseEnd(inPing: reply),
            remaining: FilterVersion.pauseRemaining(inPing: reply), now: now, elapsed: 0
        )
        #expect(timerEnd == now.addingTimeInterval(30))
        #expect(NetGuardController.restoredPauseEnd(
            pending: end, activeEnd: end, remaining: 30, now: now, elapsed: 2
        ) == now.addingTimeInterval(28))
        #expect(NetGuardController.restoredPauseEnd(
            pending: end, activeEnd: end, remaining: 30, now: now, elapsed: 30
        ) == nil)
        // Forward clock changes still respect the earlier wall-clock end.
        #expect(NetGuardController.restoredPauseEnd(
            pending: end, activeEnd: end, remaining: 300, now: now, elapsed: 0
        ) == end)
    }

    @Test func restoredTimerClearsPauseAndChecksCountry() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let controller = try controller(in: directory)
        defer { controller.pauseProtection(until: nil) }
        controller.coordinator.handle(.started)
        #expect(await controller.coordinator.checkNow())
        let end = Date().addingTimeInterval(120)
        controller.restore(.init(pauseEnds: end))
        controller.pingReceived(FilterVersion.pingReply(
            revision: 1, version: FilterVersion.of(.main), activePauseEnd: end, pauseRemaining: 0.05
        ))
        #expect(controller.isProtectionPaused)
        #expect(controller.pauseEnds == end) // Retain the identity of the extension's existing pause.
        let count = controller.coordinator.history.count
        // Generous: on a busy CI runner the main actor can be starved by thousands of parallel tests.
        let limit = ContinuousClock.now.advanced(by: .seconds(10))
        while ContinuousClock.now < limit {
            if !controller.isProtectionPaused, controller.coordinator.history.count > count { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(!controller.isProtectionPaused)
        #expect(controller.sessionState.pauseEnds == nil)
        #expect(controller.coordinator.history.count > count)
    }

    @Test(arguments: ["none", "legacy", "different", "unreachable", "missingRemaining", "expiredInTransit"])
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
            // No XPC link is started. Exercise the actual no-response timeout; a busy runner can fire it late.
            let deadline = ContinuousClock.now + .seconds(15)
            try await Task.sleep(for: .milliseconds(5000))
            while controller.sessionState.pauseEnds != nil, ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(50))
            }
        case "legacy":
            controller.pingReceived("NetGuardFilter revision 1 pause-deadline version \(FilterVersion.of(.main))")
        case "expiredInTransit":
            controller.pingReceived(FilterVersion.pingReply(
                revision: 1, version: FilterVersion.of(.main), activePauseEnd: end, pauseRemaining: 30
            ), elapsed: 30)
        case "missingRemaining":
            controller.pingReceived(FilterVersion.pingReply(
                revision: 1, version: FilterVersion.of(.main), activePauseEnd: end
            ))
        default:
            controller.pingReceived(FilterVersion.pingReply(
                revision: 1, version: FilterVersion.of(.main),
                activePauseEnd: status == "different" ? end.addingTimeInterval(30) : nil, pauseRemaining: 30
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
