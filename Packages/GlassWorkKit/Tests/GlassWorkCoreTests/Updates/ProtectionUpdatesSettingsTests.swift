import Foundation
@testable import GlassWorkCore
import NetGuardCore
import Testing

@MainActor
struct ProtectionUpdatesSettingsTests {
    @Test func oldAndInvalidIntervals() throws {
        let empty = try JSONDecoder().decode(UpdatesSettings.self, from: Data("{}".utf8))
        #expect(empty == UpdatesSettings())
        for json in ["{\"intervalHours\":0}", "{\"intervalHours\":\"bad\"}"] {
            #expect(try JSONDecoder().decode(UpdatesSettings.self, from: Data(json.utf8)).intervalHours == 6)
        }
        let old = try JSONDecoder().decode(
            UpdatesSettings.self,
            from: Data("{\"autoCheck\":false,\"greedyCasks\":true}".utf8)
        )
        #expect(!old.autoCheck && old.greedyCasks && old.excludedIDs.isEmpty)
    }

    @Test func exclusionsCoverAliasesAndKeepDistinctPackages() {
        let brew = UpdateFixture.row("brew:cask:editor", source: .homebrew, keys: ["app:editor"])
        let sparkle = UpdateFixture.row("app:editor", source: .sparkle, keys: ["alias:editor"])
        let unrelated = UpdateFixture.row("npm:editor")
        var settings = UpdatesSettings()
        settings.excludedIDs = ["alias:editor"]
        #expect(settings.project([brew, sparkle, unrelated]) == [unrelated])
        settings.excludedIDs = ["missing"]
        #expect(settings.project([brew, sparkle, unrelated]).count == 2)
        settings.excludedIDs = []
        #expect(settings.project([unrelated]) == [unrelated])
    }

    /// Excluding the Homebrew row must also hide the same tool once Homebrew is switched off, after a
    /// relaunch too.
    @Test func exclusionsOutliveTheSourceThatLinkedThem() async throws {
        let brew = UpdateFixture.row("brew:cask:swiftlint", source: .homebrew, keys: ["brew:swiftlint"])
        let tool = UpdateFixture.row("coding-tool:swiftlint", source: .codingTools, keys: ["brew:swiftlint"])
        let sources: [any UpdateSource] = [
            UpdateTestSource(id: .homebrew) { [brew] }, UpdateTestSource(id: .codingTools) { [tool] },
        ]
        let store = UpdatesStore(sources: sources)
        await store.check()
        var settings = UpdatesSettings()
        settings.exclude(brew.id, known: store.knownUpdates)
        settings.enabledSources.remove(.homebrew)
        store.apply(settings)
        #expect(store.updates.isEmpty)

        let url = FileManager.default.temporaryDirectory.appending(path: "updates-settings-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let file = SettingsFile(url: url)
        var app = AppSettings()
        app.updates = settings
        try file.save(app)
        let relaunched = UpdatesStore(sources: sources)
        let loaded = try file.load()
        let saved = try #require(loaded)
        relaunched.apply(saved.updates)
        await relaunched.check()
        #expect(relaunched.updates.isEmpty)

        app.updates.include(brew.id)
        try file.save(app)
        #expect(try file.load()?.updates.excludedAliases.isEmpty == true)
    }

    @Test func intervalRespectsLaunchDelayAndPauses() {
        let now = Date(timeIntervalSince1970: 1000)
        var schedule = UpdatesSchedule(launchedAt: now)
        for hours in UpdatesSettings.intervalChoices {
            let interval = TimeInterval(hours * 3600)
            #expect(schedule.nextRunDate(lastCheck: now, automatic: true, moduleEnabled: true, interval: interval)
                == now.addingTimeInterval(interval))
            #expect(!schedule.isDue(
                at: now.addingTimeInterval(119),
                lastCheck: nil,
                automatic: true,
                interval: interval
            ))
        }
        schedule.pauseReasons = ["sleep"]
        #expect(schedule.nextRunDate(lastCheck: nil, automatic: true, moduleEnabled: true, interval: 3600) == nil)
    }

    @Test func excludedRowsDisappearImmediatelyFromModelAndBatches() async {
        let row = UpdateFixture.row("npm:editor")
        let store = UpdatesStore(sources: [UpdateTestSource(id: .npm) { [row] }])
        let model = UpdatesModel(store: store)
        await store.check()
        #expect(model.count == 1)
        var settings = UpdatesSettings()
        settings.excludedIDs = [row.id]
        store.apply(settings)
        #expect(model.updates.isEmpty && model.backgroundUpdates.isEmpty && model.rows(in: .developer).isEmpty)
        store.apply(UpdatesSettings())
        #expect(model.count == 1)
    }

    @Test func updatesResetSaveReloadPreservesFutureKeys() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "updates-settings-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: url) }
        try Data("{\"updates\":{\"future\":true,\"intervalHours\":24,\"excludedIDs\":[\"npm:editor\"]}}".utf8)
            .write(to: url)
        let file = SettingsFile(url: url)
        let loaded = try file.load()
        var app = try #require(loaded)
        #expect(app.updates.intervalHours == 24)
        app.updates = UpdatesSettings()
        let data = try file.save(app)
        #expect(try file.load()?.updates == UpdatesSettings())
        let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect((json["updates"] as? [String: Any])?["future"] as? Bool == true)
    }

    @Test func protectionResetPreservesUnknownSourceFieldsAndNull() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "protection-settings-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: url) }
        var initial = GuardSettings()
        initial.proxyWatch = ProxyEndpoint(host: "localhost", port: 8080)
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(initial)) as? [String: Any])
        json["future"] = true
        var sources = try #require(json["sources"] as? [[String: Any]])
        sources[0]["futureSource"] = "keep"
        json["sources"] = sources
        try JSONSerialization.data(withJSONObject: json).write(to: url)
        let store = NetGuardSettingsStore(url: url)
        store.update { $0 = GuardSettings(); $0.freshnessSeconds = nil }
        let reloaded = NetGuardSettingsStore(url: url).settings
        #expect(reloaded.proxyWatch == nil && reloaded.freshnessSeconds == nil)
        store.update { $0 = GuardSettings() }
        #expect(NetGuardSettingsStore(url: url).settings == GuardSettings())
        let saved = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        #expect(saved["future"] as? Bool == true)
        #expect((saved["sources"] as? [[String: Any]])?.first?["futureSource"] as? String == "keep")
    }
}
