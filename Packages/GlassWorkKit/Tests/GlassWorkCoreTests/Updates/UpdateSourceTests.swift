import Foundation
@testable import GlassWorkCore
import Testing

struct UpdateSourceTests {
    @Test func processEnvironmentSupportsGUIExecutablePaths() async throws {
        let environment = UpdateCommandReader.toolEnvironment()
        let paths = try #require(environment["PATH"]).components(separatedBy: ":")
        #expect(paths.contains("/opt/homebrew/bin"))
        #expect(paths.contains("/usr/local/bin"))
        #expect(Set(paths).count == paths.count)
        let output = try await ProcessRunner(environment: ["GW_UPDATES_TEST": "available"]).run(
            "/usr/bin/printenv", arguments: ["GW_UPDATES_TEST"], timeout: 2
        )
        #expect(output.status == 0)
        #expect(output.stdout == "available\n")
    }

    @Test func optionalToolsAreSilent() async throws {
        let runner = UpdateTestRunner()
        let commands = await runner.commands(installed: [])
        let http = UpdateTestHTTP()
        let sources = UpdateSources.base(commands: commands, http: http, catalog: UpdateTestCatalog(entries: []))
        for source in sources { #expect(try await source.check().isEmpty) }
        #expect(await runner.calls.isEmpty)
        #expect(await http.requests.isEmpty)
    }

    @Test func vanishedExecutableIsSilentButTimeoutIsReported() async throws {
        let runner = UpdateTestRunner(failure: .notFound("npm"))
        let commands = await runner.commands(timeout: 0.1, installed: ["npm"])
        #expect(try await NPMUpdateSource(commands: commands).check().isEmpty)
        let timed = UpdateTestRunner(failure: .timedOut("npm"))
        let timedCommands = await timed.commands(timeout: 0.1, installed: ["npm"])
        await #expect(throws: ProcessRunnerError.timedOut("npm")) {
            try await NPMUpdateSource(commands: timedCommands).check()
        }
        #expect(await timed.calls.first?.timeout == 0.1)
    }

    @Test func commandArgumentsStatusesAndTimeouts() async throws {
        let outputs = try [
            "/usr/sbin/softwareupdate": ProcessOutput(
                status: 0,
                stdout: UpdateFixture.text("softwareupdate.txt"),
                stderr: ""
            ),
            "mas": ProcessOutput(status: 0, stdout: UpdateFixture.text("mas-outdated.txt"), stderr: ""),
            "brew": ProcessOutput(status: 0, stdout: UpdateFixture.text("brew-outdated.json"), stderr: ""),
            "npm": ProcessOutput(status: 1, stdout: UpdateFixture.text("npm-outdated.json"), stderr: ""),
            "rustup": ProcessOutput(status: 0, stdout: UpdateFixture.text("rustup-check.txt"), stderr: ""),
            "gem": ProcessOutput(status: 0, stdout: UpdateFixture.text("gem-outdated.txt"), stderr: ""),
        ]
        let runner = UpdateTestRunner(outputs: outputs)
        let commands = await runner.commands(timeout: 3, installed: Set(outputs.keys))
        #expect(try await MacOSUpdateSource(commands: commands).check().count == 2)
        #expect(try await AppStoreUpdateSource(commands: commands).check().count == 2)
        #expect(try await HomebrewUpdateSource(commands: commands, greedyCasks: true).check().count == 2)
        #expect(try await NPMUpdateSource(commands: commands).check().count == 2)
        #expect(try await RustupUpdateSource(commands: commands).check().count == 2)
        #expect(try await GemUpdateSource(commands: commands).check().count == 2)
        let calls = await runner.calls
        #expect(calls.map(\.arguments) == [
            ["--list", "--no-scan"], ["outdated"], ["outdated", "--json=v2", "--greedy"],
            ["outdated", "-g", "--json"], ["check"], ["outdated"],
        ])
        #expect(calls.allSatisfy { $0.timeout == 3 })
        let failed = UpdateTestRunner(outputs: ["brew": ProcessOutput(status: 2, stdout: "{}", stderr: "failed")])
        let failedCommands = await failed.commands(installed: ["brew"])
        await #expect(throws: UpdateError.commandFailed("brew", 2)) {
            try await HomebrewUpdateSource(commands: failedCommands).check()
        }
    }

    @Test func storeFallbackUsesReceiptRegionAndLimit() async throws {
        let runner = UpdateTestRunner()
        let http = try UpdateTestHTTP(data: UpdateFixture.data("store-lookup.json"))
        let commands = await runner.commands(installed: [])
        let catalog = UpdateTestCatalog(entries: [UpdateFixture.app(), UpdateFixture.app(store: true)])
        let source = AppStoreUpdateSource(
            commands: commands,
            http: http,
            catalog: catalog,
            region: "GB",
            requestLimit: 1
        )
        #expect(try await source.check().count == 1)
        let request = try #require(await http.requests.first)
        let items = URLComponents(url: request.url, resolvingAgainstBaseURL: false)?.queryItems
        #expect(items?.first(where: { $0.name == "bundleId" })?.value == "com.example.Editor")
        #expect(items?.first(where: { $0.name == "country" })?.value == "GB")
        #expect(request.timeout > 0)
        #expect(await http.requests.count == 1)
        let none = AppStoreUpdateSource(commands: commands, http: http, catalog: catalog, requestLimit: 0)
        #expect(try await none.check().isEmpty)
        #expect(await http.requests.count == 1)
    }

    @Test func sparkleExcludesOtherManagersAndHTTPAndComparesBuilds() async throws {
        let http = try UpdateTestHTTP(data: UpdateFixture.data("appcast.xml"))
        let catalog = UpdateTestCatalog(entries: [
            UpdateFixture.app(store: true), UpdateFixture.app(brew: true),
            UpdateFixture.app(feed: "http://example.com/feed.xml"), UpdateFixture.app(),
            UpdateFixture.app(build: "501"),
        ])
        let source = SparkleUpdateSource(catalog: catalog, http: http, requestLimit: 1)
        let rows = try await source.check()
        #expect(rows.count == 1)
        #expect(rows[0].action == .openApp(URL(filePath: "/Applications/Editor.app")))
        #expect(await http.requests.count == 1)
        let current = SparkleUpdateSource(
            catalog: UpdateTestCatalog(entries: [UpdateFixture.app(build: "501")]), http: http
        )
        #expect(try await current.check().isEmpty)
    }

    @Test func pipxUsesBoundedPublicRegistryRequests() async throws {
        let runner = try UpdateTestRunner(outputs: [
            "pipx": ProcessOutput(status: 0, stdout: UpdateFixture.text("pipx-list.json"), stderr: ""),
        ])
        let http = try UpdateTestHTTP(data: UpdateFixture.data("pypi.json"))
        let commands = await runner.commands(installed: ["pipx"])
        let rows = try await PipxUpdateSource(commands: commands, http: http, requestLimit: 1).check()
        #expect(rows.count == 1)
        #expect(rows[0].action == .command(argv: ["pipx", "upgrade", "httpie"], needsTerminal: false))
        #expect(await runner.calls.first?.arguments == ["list", "--json"])
        #expect(await http.requests.first?.url.absoluteString == "https://pypi.org/pypi/httpie/json")
        #expect(await http.requests.count == 1)
    }

    @Test func batchFailuresAreReported() async throws {
        let http = UpdateTestHTTP(failure: .httpStatus(503))
        let source = SparkleUpdateSource(catalog: UpdateTestCatalog(entries: [UpdateFixture.app()]), http: http)
        do {
            _ = try await source.check()
            Issue.record("Expected the batch failure")
        } catch let failure as UpdateSourceFailure {
            #expect(failure.updates.isEmpty)
            #expect(failure.messages.count == 1)
        }
    }

    @Test func insecureURLsAreRejectedBeforeNetworking() async throws {
        await #expect(throws: UpdateError.insecureURL) {
            try await UpdateHTTPClient().get(URL(string: "http://example.com/feed")!, timeout: 1)
        }
        #expect(try !UpdateHTTPClient.isHTTPS(#require(URL(string: "https://user:password@example.com/feed"))))
        #expect(!UpdateHTTPClient.isHTTPS(URL(filePath: "/tmp/feed")))
        #expect(try UpdateHTTPClient.isHTTPS(#require(URL(string: "https://example.com/feed"))))
    }
}
