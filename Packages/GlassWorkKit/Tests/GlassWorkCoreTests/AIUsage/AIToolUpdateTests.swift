import Foundation
@testable import GlassWorkCore
import Testing

private enum AIToolUpdateFixture {
    static func data(_ name: String) throws -> Data {
        let url = try #require(Bundle.module.url(
            forResource: name, withExtension: nil, subdirectory: "AIUsageFixtures/Updates"
        ))
        return try Data(contentsOf: url)
    }

    static func text(_ name: String) throws -> String { try String(decoding: data(name), as: UTF8.self) }
}

struct AIToolUpdateTests {
    @Test(arguments: [
        ["claude", "2.0.76"], ["codex", "0.77.0"], ["gemini", "0.21.2"],
        ["copilot", "0.0.370"], ["opencode", "1.0.200"], ["aider", "0.86.1"],
    ])
    func installedVersions(values: [String]) throws {
        let output = try AIToolUpdateFixture.text("\(values[0])-version.txt")
        #expect(AIToolUpdateSource.parseInstalledVersion(output) == values[1])
    }

    @Test func registryFormatsAndReleaseTags() throws {
        #expect(try AIToolUpdateSource.parseNPM(AIToolUpdateFixture.data("npm-latest.json")) == "0.78.0")
        #expect(try AIToolUpdateSource.parseRelease(AIToolUpdateFixture.data("github-latest.json")) == "0.78.0")
        #expect(try PipxUpdateSource.parseLatest(AIToolUpdateFixture.data("pypi-latest.json")) == "0.87.0")
        #expect(AIToolUpdateSource.parseInstalledVersion("v1.2.3-beta.1+build.2") == "1.2.3-beta.1+build.2")
        #expect(AIToolUpdateSource.parseInstalledVersion("not a version") == nil)
        #expect(try AIToolUpdateSource.parseRelease(Data(
            #"{"tag_name":"v1.2.3-beta.1","draft":false,"prerelease":true}"#.utf8
        )) == nil)
        #expect(throws: (any Error).self) { try AIToolUpdateSource.parseNPM(Data("{}".utf8)) }
    }

    @Test func missingToolsMakeNoRequests() async throws {
        let runner = UpdateTestRunner()
        let http = UpdateTestHTTP()
        let commands = await runner.commands(installed: [])
        #expect(try await AIToolUpdateSource(commands: commands, http: http).check().isEmpty)
        #expect(await runner.calls.isEmpty)
        #expect(await http.requests.isEmpty)
        let sources = UpdateSources.standard(commands: commands, http: http, catalog: UpdateTestCatalog(entries: []))
        #expect(Set(sources.map(\.id)) == Set(UpdateSourceID.allCases))
    }

    @Test func allToolsUseTheirRegistryAndInstalledUpdateMethod() async throws {
        var outputs: [String: ProcessOutput] = [:]
        for tool in AIToolUpdateSource.Tool.allCases {
            outputs[tool.rawValue] = try ProcessOutput(
                status: 0, stdout: AIToolUpdateFixture.text("\(tool.rawValue)-version.txt"), stderr: ""
            )
        }
        let runner = UpdateTestRunner(outputs: outputs)
        let commands = await runner.commands(
            timeout: 1,
            installed: Set(outputs.keys).union(["npm", "/venv/bin/python"])
        )
        let http = try UpdateTestHTTP(data: Data(#"{"version":"3.1.0"}"#.utf8), responses: [
            "https://pypi.org/pypi/aider-chat/json": AIToolUpdateFixture.data("pypi-latest.json"),
        ])
        let source = AIToolUpdateSource(commands: commands, http: http, resolvedPath: { name in
            switch name {
            case "claude": "/home/.local/share/claude/versions/2.0.76"
            case "aider": "/venv/bin/aider"
            case "opencode": "/home/.opencode/bin/opencode"
            default: "/node_modules/\(name)/bin/main.js"
            }
        })
        let rows = try await source.check()
        #expect(rows.count == 6)
        #expect(rows.first { $0.name == "Claude Code" }?.action == .command(
            argv: ["claude", "update"],
            needsTerminal: false
        ))
        #expect(rows.first { $0.name == "Codex CLI" }?.action == .command(
            argv: ["npm", "install", "-g", "@openai/codex@latest"], needsTerminal: true
        ))
        #expect(rows.first { $0.name == "Gemini CLI" }?.action == .command(
            argv: ["npm", "install", "-g", "@google/gemini-cli@latest"], needsTerminal: true
        ))
        #expect(rows.first { $0.name == "GitHub Copilot CLI" }?.action == .command(
            argv: ["npm", "install", "-g", "@github/copilot@latest"], needsTerminal: true
        ))
        #expect(rows.first { $0.name == "OpenCode" }?.action == .command(
            argv: ["opencode", "upgrade"],
            needsTerminal: true
        ))
        #expect(rows.first { $0.name == "Aider" }?.action == .command(
            argv: ["/venv/bin/python", "-m", "pip", "install", "--upgrade", "aider-chat"], needsTerminal: true
        ))
        await verifyCommands(runner: runner, http: http)
    }

    private func verifyCommands(runner: UpdateTestRunner, http: UpdateTestHTTP) async {
        let calls = await runner.calls
        #expect(calls.count == 6)
        #expect(calls.allSatisfy { $0.arguments == ["--version"] && $0.timeout == 1 })
        let urls = await http.requests.map(\.url.absoluteString)
        #expect(urls.contains("https://registry.npmjs.org/@anthropic-ai/claude-code/latest"))
        #expect(urls.contains("https://registry.npmjs.org/@openai/codex/latest"))
        #expect(urls.contains("https://registry.npmjs.org/@google/gemini-cli/latest"))
        #expect(urls.contains("https://registry.npmjs.org/@github/copilot/latest"))
        #expect(urls.contains("https://registry.npmjs.org/opencode-ai/latest"))
    }

    @Test func nativeAndHomebrewCodexUseGitHubReleases() async throws {
        let runner = try UpdateTestRunner(outputs: [
            "codex": ProcessOutput(status: 0, stdout: AIToolUpdateFixture.text("codex-version.txt"), stderr: ""),
        ])
        let commands = await runner.commands(installed: ["codex", "brew"])
        let http = try UpdateTestHTTP(data: AIToolUpdateFixture.data("github-latest.json"))
        let native = AIToolUpdateSource(commands: commands, http: http, resolvedPath: { _ in "/home/.local/bin/codex" })
        let rows = try await native.check()
        #expect(rows.first?.latestVersion == "0.78.0")
        #expect(try rows.first?
            .action == .openURL(#require(URL(string: "https://github.com/openai/codex/releases/latest"))))
        let brewed = AIToolUpdateSource(commands: commands, http: http, resolvedPath: { _ in
            "/opt/homebrew/Caskroom/codex/0.77.0/codex"
        })
        #expect(try await brewed.check().first?.action == .command(
            argv: ["brew", "upgrade", "codex"],
            needsTerminal: true
        ))
        #expect(await http.requests.allSatisfy { $0.url.host == "api.github.com" })
    }

    @Test func deduplicatesAcrossPackageManagers() async throws {
        let runner = UpdateTestRunner(outputs: ["codex": ProcessOutput(
            status: 0,
            stdout: "codex-cli 0.77.0",
            stderr: ""
        )])
        let commands = await runner.commands(installed: ["codex", "npm"])
        let http = try UpdateTestHTTP(data: AIToolUpdateFixture.data("npm-latest.json"))
        let rows = try await AIToolUpdateSource(commands: commands, http: http, resolvedPath: { _ in
            "/node_modules/@openai/codex/bin/codex.js"
        }).check()
        let npm = try NPMUpdateSource.parse(Data(#"{"@openai/codex":{"current":"0.77.0","latest":"0.78.0"}}"#.utf8))
        #expect(AvailableUpdate.deduplicated(rows + npm) == rows)
        let brew = UpdateFixture.row("brew:cask:codex", source: .homebrew, keys: ["brew:codex"])
        #expect(AvailableUpdate.deduplicated(rows + npm + [brew]) == [brew])
    }

    @Test func failuresAreIsolatedToTheInstalledTool() async throws {
        let runner = UpdateTestRunner(outputs: ["codex": ProcessOutput(
            status: 0,
            stdout: "codex-cli 0.77.0",
            stderr: ""
        )])
        let commands = await runner.commands(installed: ["codex"])
        let http = UpdateTestHTTP(failure: .httpStatus(429))
        do {
            _ = try await AIToolUpdateSource(commands: commands, http: http).check()
            Issue.record("Expected registry failure")
        } catch let failure as UpdateSourceFailure {
            #expect(failure.messages.count == 1)
            #expect(failure.messages[0].contains("Codex CLI"))
        }
    }

    @Test func pipxEnvironmentAndSecondMajorRegistry() async throws {
        let runner = UpdateTestRunner(outputs: [
            "aider": ProcessOutput(status: 0, stdout: "aider 0.86.1", stderr: ""),
            "opencode": ProcessOutput(status: 0, stdout: "2.0.0", stderr: ""),
        ])
        let commands = await runner.commands(installed: ["aider", "opencode", "pipx", "npm"])
        let http = try UpdateTestHTTP(data: Data(#"{"version":"2.1.0"}"#.utf8), responses: [
            "https://pypi.org/pypi/aider-chat/json": AIToolUpdateFixture.data("pypi-latest.json"),
        ])
        let source = AIToolUpdateSource(commands: commands, http: http, resolvedPath: { name in
            name == "aider" ? "/home/pipx/venvs/aider-chat-test/bin/aider" : "/node_modules/@opencode/cli/bin/opencode"
        })
        let rows = try await source.check()
        #expect(rows.first { $0.name == "Aider" }?.action == .command(
            argv: ["pipx", "upgrade", "aider-chat-test"], needsTerminal: false
        ))
        #expect(rows.first { $0.name == "OpenCode" }?.action == .command(
            argv: ["npm", "install", "-g", "@opencode/cli@latest"], needsTerminal: true
        ))
        #expect(await http.requests
            .contains { $0.url.absoluteString == "https://registry.npmjs.org/@opencode/cli/latest" })
    }

    @Test func nativeLocationIsFoundWithoutShellPATH() async throws {
        let path = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".opencode/bin/opencode").path
        let runner = UpdateTestRunner(outputs: [path: ProcessOutput(status: 0, stdout: "1.0.200", stderr: "")])
        let commands = await runner.commands(installed: [path])
        let http = UpdateTestHTTP(data: Data(#"{"version":"1.0.201"}"#.utf8))
        let rows = try await AIToolUpdateSource(commands: commands, http: http).check()
        #expect(rows.first?.action == .command(argv: [path, "upgrade"], needsTerminal: true))
        #expect(await runner.calls.first?.executable == path)
    }
}
