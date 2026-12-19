import Foundation
@testable import GlassWorkCore
import Testing

@MainActor
struct UpdatesModelTests {
    private func row(
        _ id: String, source: UpdateSourceID = .npm,
        action: UpdateAction = .command(argv: ["/test/update", "package"], needsTerminal: false)
    ) -> AvailableUpdate {
        AvailableUpdate(
            id: id, source: source, name: id, installedVersion: "1", latestVersion: "2", action: action
        )
    }

    private func model(
        _ rows: [AvailableUpdate],
        runner: any ProcessRunning = UpdateTestRunner()
    ) async -> UpdatesModel {
        let sources = UpdateSourceID.allCases.map { id in
            UpdateTestSource(id: id) { rows.filter { $0.source == id } }
        }
        let model = UpdatesModel(store: UpdatesStore(sources: sources), runner: runner)
        await model.store.check()
        return model
    }

    @Test func groupsCountAndBatchEligibility() async throws {
        let rows = try [
            row("npm"), row("brew", source: .homebrew), row("rust", source: .rustup),
            row("cask", source: .homebrew, action: .command(argv: ["/brew", "upgrade"], needsTerminal: true)),
            row("system", source: .macOS, action: .openURL(#require(URL(string: "https://example.com")))),
        ]
        let model = await model(rows)
        #expect(model.count == 5)
        #expect(model.rows(in: .developer).map(\.id) == ["npm", "rust"])
        #expect(model.rows(in: .apps).isEmpty)
        #expect(model.canUpdateAll(source: .npm))
        #expect(model.canUpdateAll(source: .homebrew))
        #expect(!model.canUpdateAll(source: .macOS))
        #expect(!model.canUpdateAll(source: .gems))
    }

    @Test func checksNeverExecuteAndSuccessfulCommandsReportOutput() async {
        let runner = UpdateTestRunner(outputs: ["/test/update": ProcessOutput(status: 0, stdout: "Done", stderr: "")])
        let update = row("package")
        let model = await model([update], runner: runner)
        #expect(await runner.calls.isEmpty)
        await model.run(update)
        // The automatic check is authoritative even when the package remains pinned.
        #expect(model.state(for: update) == nil)
        #expect(model.count == 1)
        #expect(model.canUpdateAll(source: .npm))
        #expect(await runner.calls.count == 1)
        #expect(await runner.calls.first?.arguments == ["package"])
        await model.check()
        #expect(model.count == 1)
        #expect(model.state(for: update) == nil)
        #expect(await runner.calls.count == 1)
    }

    @Test func failedBatchContinuesAndCanBeRetried() async {
        let runner = UpdateTestRunner(outputs: ["/test/update": ProcessOutput(status: 1, stdout: "", stderr: "Failed")])
        let first = row("a")
        let model = await model([first, row("b")], runner: runner)
        await model.runAll(source: .npm)
        #expect(model.state(for: first) == .failed("Failed"))
        #expect(await runner.calls.count == 2)
        await model.run(first)
        #expect(await runner.calls.count == 3)
        #expect(model.count == 2)
        #expect(model.canUpdateAll(source: .npm))
    }

    @Test func terminalAndOpenActionsNeverUseRunner() async {
        let runner = UpdateTestRunner()
        let terminal = row("terminal", action: .command(argv: ["/brew", "upgrade"], needsTerminal: true))
        let privileged = row("privileged", action: .command(argv: ["/usr/bin/sudo", "tool"], needsTerminal: false))
        let app = row("app", action: .openApp(URL(filePath: "/Applications/Editor.app")))
        let model = await model([terminal, privileged, app], runner: runner)
        var opened: [UpdateAction] = []
        model.open = { opened.append($0) }
        for update in [terminal, privileged, app] { await model.run(update) }
        #expect(opened == [terminal.action, privileged.action, app.action])
        #expect(await runner.calls.isEmpty)
        #expect(model.state(for: terminal) == .terminalOpened)
        #expect(model.state(for: app) == .opened)
        #expect(model.count == 3)
    }

    @Test func enabledSourcesAndRetryStayScoped() async {
        let model = await model([row("npm"), row("brew", source: .homebrew)])
        let last = model.store.lastCheckDate
        var settings = UpdatesSettings()
        settings.enabledSources = [.npm]
        model.store.apply(settings)
        #expect(model.count == 1)
        await model.store.check(only: [.npm])
        #expect(model.store.lastCheckDate == last)
        #expect(model.rows(in: .homebrew).isEmpty)
    }

    @Test func shellArgumentsStayLiteral() {
        let script = UpdateAction.terminalScript(argv: ["/path with spaces/tool", "a'b", "$(touch /tmp/unwanted)"])
        #expect(script.contains("'/path with spaces/tool' 'a'\\''b' '$(touch /tmp/unwanted)'"))
        #expect(script.hasPrefix("#!/bin/zsh\n"))
        #expect(script.contains("/bin/rm -f -- \"$0\""))
    }
}

struct UpdatesSettingsTests {
    @Test func oldAndPartialSettingsUseDefaults() throws {
        let old = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
        #expect(old.updates.autoCheck)
        #expect(!old.updates.greedyCasks)
        #expect(old.updates.enabledSources == Set(UpdateSourceID.allCases))
        #expect(old.module(.updates)?.mode == .off)
        let partial = try JSONDecoder().decode(AppSettings.self, from: Data(
            #"{"updates":{"enabledSources":["npm","futureSource"],"greedyCasks":true}}"#.utf8
        ))
        #expect(partial.updates.autoCheck)
        #expect(partial.updates.greedyCasks)
        #expect(partial.updates.enabledSources == [.npm])
    }

    @Test func settingsFilePreservesUnknownKeys() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = SettingsFile(url: directory.appending(path: "settings.json"))
        try Data(#"{"future":42,"updates":{"futureOption":true}}"#.utf8).write(to: file.url)
        var settings = try #require(try file.load())
        settings.updates.autoCheck = false
        try file.save(settings)
        let json = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file.url)) as? [String: Any])
        #expect(json["future"] as? Int == 42)
        #expect((json["updates"] as? [String: Any])?["futureOption"] as? Bool == true)
        #expect(try file.load()?.updates.autoCheck == false)
        let saved = try Data(contentsOf: file.url)
        try file.save(#require(try file.load()))
        #expect(try Data(contentsOf: file.url) == saved)
    }

    @Test func launchDelaySixHoursAndOverlappingPauses() {
        let launch = Date(timeIntervalSince1970: 1000)
        var schedule = UpdatesSchedule(launchedAt: launch)
        #expect(!schedule.isDue(at: launch, lastCheck: nil, automatic: true))
        #expect(!schedule.isDue(at: launch.addingTimeInterval(119), lastCheck: nil, automatic: true))
        let first = launch.addingTimeInterval(120)
        #expect(schedule.isDue(at: first, lastCheck: nil, automatic: true))
        #expect(!schedule.isDue(at: first, lastCheck: nil, automatic: false))
        #expect(!schedule.isDue(at: first.addingTimeInterval(21599), lastCheck: first, automatic: true))
        let due = first.addingTimeInterval(21600)
        #expect(schedule.isDue(at: due, lastCheck: first, automatic: true))
        schedule.pauseReasons = ["sleep", "lock"]
        schedule.pauseReasons.remove("sleep")
        #expect(!schedule.isDue(at: due, lastCheck: first, automatic: true))
        schedule.pauseReasons.remove("lock")
        #expect(schedule.isDue(at: due, lastCheck: first, automatic: true))
    }
}
