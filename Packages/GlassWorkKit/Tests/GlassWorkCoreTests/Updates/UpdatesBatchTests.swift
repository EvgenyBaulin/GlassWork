import Foundation
@testable import GlassWorkCore
import Testing

private actor BatchCheckCount {
    var value = 0
    func increment() { value += 1 }
}

@MainActor
struct UpdatesBatchTests {
    private func row(
        _ id: String, _ source: UpdateSourceID,
        action: UpdateAction = .command(argv: ["/test/update"], needsTerminal: false)
    ) -> AvailableUpdate {
        AvailableUpdate(id: id, source: source, name: id, installedVersion: "1", latestVersion: "2", action: action)
    }

    private func model(
        _ rows: [AvailableUpdate],
        runner: any ProcessRunning = UpdateTestRunner()
    ) async -> UpdatesModel {
        let sources = UpdateSourceID.allCases.map { source in
            UpdateTestSource(id: source) { rows.filter { $0.source == source } }
        }
        let model = UpdatesModel(store: UpdatesStore(sources: sources), runner: runner)
        await model.check()
        return model
    }

    @Test func eligibilityAndOrderingSeparateBackgroundTerminalAndManual() async throws {
        let terminal = row("brew:cask:terminal", .homebrew, action: .command(argv: ["/brew"], needsTerminal: true))
        let sudo = row("sudo", .gems, action: .command(argv: ["/usr/bin/sudo", "gem"], needsTerminal: false))
        let manual = try row("store", .appStore, action: .openURL(#require(URL(string: "https://apps.apple.com/test"))))
        let rows = [
            row("tools", .codingTools), row("rustup", .rustup), row("gem", .gems), row("pipx", .pipx),
            row("npm", .npm), row("brew:cask:background", .homebrew), row("brew:formula:z", .homebrew),
            row("brew:formula:a", .homebrew), row("system", .macOS), terminal, sudo, manual,
            row("empty", .npm, action: .command(argv: [""], needsTerminal: false)),
        ]
        let model = await model(rows)
        #expect(model.backgroundUpdates.map(\.id) == [
            "brew:formula:a", "brew:formula:z", "brew:cask:background", "npm", "pipx", "gem", "rustup", "tools",
        ])
        #expect(model.terminalUpdates.map(\.id) == [terminal.id, sudo.id])
        #expect(model.manualUpdates == [manual])
        #expect(!model.canUpdateAll(source: .macOS))
    }

    @Test func batchEnqueuesDuringAnotherCommandWithoutDuplicates() async {
        let runner = QueuedUpdateRunner()
        let rows = [row("npm", .npm), row("brew:formula:a", .homebrew), row("pipx", .pipx)]
        let model = await model(rows, runner: runner)
        model.queue.enqueue([rows[0]])
        for _ in 0 ..< 10000 where await runner.calls.isEmpty { await Task.yield() }
        #expect(model.hasRunningUpdate)
        let batch = Task { await model.runAll() }
        for _ in 0 ..< 10000 where model.queue.pending.count < 2 { await Task.yield() }
        #expect(model.queue.pending.map(\.id) == ["brew:formula:a", "pipx"])
        await model.run(rows[0])
        await model.run(rows[1])
        #expect(model.queue.total == 3)
        model.queue.remove(id: rows[1].id)
        model.queue.remove(id: rows[2].id)
        model.queue.cancelRunning()
        await batch.value
        #expect(await runner.calls.count == 1)
    }

    @Test func oneRefreshAfterWholeQueueAndNoCommandsOnCheck() async {
        let count = BatchCheckCount()
        let runner = UpdateTestRunner()
        let rows = [row("a", .npm), row("b", .npm)]
        let source = UpdateTestSource(id: .npm) {
            await count.increment()
            return await count.value == 1 ? rows : []
        }
        let model = UpdatesModel(store: UpdatesStore(sources: [source]), runner: runner)
        await model.check()
        #expect(await runner.calls.isEmpty)
        await model.runAll()
        #expect(await runner.calls.count == 2)
        #expect(await count.value == 2)
        #expect(model.updates.isEmpty)
        #expect(!model.hasRunningUpdate)
    }

    @Test func combinedTerminalLaunchAndOpenAllNeverUseRunnerOrIncludeMacOS() async throws {
        let runner = UpdateTestRunner()
        let terminal = row("terminal", .gems, action: .command(argv: ["/gem", "update"], needsTerminal: true))
        let cask = row("brew:cask:editor", .homebrew, action: .command(argv: ["/brew"], needsTerminal: true))
        let app = row("editor", .sparkle, action: .openApp(URL(filePath: "/Applications/Editor.app")))
        let store = try row("pages", .appStore, action: .openURL(#require(URL(string: "https://apps.apple.com"))))
        let system = row("system", .macOS, action: .command(argv: ["/softwareupdate"], needsTerminal: true))
        let model = await model([terminal, cask, app, store, system], runner: runner)
        var batches: [[AvailableUpdate]] = []
        var opened: [UpdateAction] = []
        model.openTerminal = { batches.append($0) }
        model.open = { opened.append($0) }
        await model.runAllInTerminal()
        await model.runAllInTerminal()
        await model.openAll()
        await model.openAll()
        #expect(batches == [[cask, terminal]])
        #expect(opened == [app.action, store.action])
        #expect(model.state(for: terminal) == .terminalOpened)
        #expect(model.state(for: system) == nil)
        #expect(await runner.calls.isEmpty)
    }
}

struct UpdateTerminalScriptTests {
    @Test func escapesEveryArgumentAndLabelAndContinuesAfterErrors() {
        let script = UpdateAction.terminalScript(
            commands: [["/path with spaces/tool", "a'b", "$(touch /tmp/unwanted)", "line\nbreak"], ["/next", "--flag"]],
            names: ["First ' $(command)", "Second"]
        )
        #expect(script.hasPrefix("#!/bin/zsh\nunsetopt ERR_EXIT ERR_RETURN\n"))
        #expect(script.contains("if '/path with spaces/tool' 'a'\\''b' '$(touch /tmp/unwanted)' 'line\nbreak'; then"))
        #expect(script.contains("print -r -- 'First '\\'' $(command)'"))
        #expect(script.contains("fi\n\nprint -r -- 'Second'\nif '/next' '--flag'; then"))
        #expect(script.components(separatedBy: "result=$?").count == 3)
        #expect(script.contains("print -r -- 'Update summary'"))
        #expect(script.contains("'Updated'\": $succeeded; \"'Update failed'\": $failed\""))
        #expect(script.contains("summary+=('Update failed'\" ($result): \""))
        #expect(script.contains("printf '%s\\n' \"${summary[@]}\""))
        #expect(script.contains("trap '/bin/rm -f -- \"$0\"; /bin/rmdir -- \"${0:h}\" 2>/dev/null' EXIT"))
        #expect(script.hasSuffix("(( failed == 0 ))\n"))
        #expect(!script.contains("set -e"))
    }

    @Test func validatesPasswordOnceInsideTerminalForExplicitSudoCommands() {
        let script = UpdateAction.terminalScript(commands: [
            ["/usr/bin/sudo", "one"], ["/usr/bin/sudo", "two"],
        ])
        #expect(script.components(separatedBy: "/usr/bin/sudo -v || exit $?").count == 2)
        #expect(script.contains("if '/usr/bin/sudo' 'one'; then"))
        #expect(script.contains("if '/usr/bin/sudo' 'two'; then"))
    }

    @Test func combinedTerminalBatchKeepsCredentialsUntilExit() {
        let script = UpdateAction.terminalScript(
            commands: [["/brew", "upgrade", "--cask", "editor"], ["/gem", "update", "package"]],
            keepCredentials: true
        )
        #expect(script.components(separatedBy: "/usr/bin/sudo -v || exit $?").count == 2)
        #expect(script.contains("while /bin/kill -0 $$ 2>/dev/null; do"))
        #expect(script.contains("/usr/bin/sudo -n -v 2>/dev/null\n    /bin/sleep 30"))
        #expect(script.contains("credential_keeper=$!"))
        #expect(script.contains("/bin/kill \"$credential_keeper\" 2>/dev/null"))
        #expect(script.contains("trap cleanup_credentials EXIT"))
        #expect(script.contains("if '/brew' 'upgrade' '--cask' 'editor'; then"))
        #expect(script.contains("if '/gem' 'update' 'package'; then"))
    }
}
