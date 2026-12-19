import Foundation
@testable import GlassWorkCore
import Testing

enum UpdateFixture {
    static func data(_ name: String) throws -> Data {
        let url = try #require(Bundle.module.url(
            forResource: name,
            withExtension: nil,
            subdirectory: "Fixtures/Updates"
        ))
        return try Data(contentsOf: url)
    }

    static func text(_ name: String) throws -> String { try String(decoding: data(name), as: UTF8.self) }

    static func app(
        version: String = "1.2.3", build: String = "456", store: Bool = false, brew: Bool = false,
        feed: String = "https://example.com/appcast.xml"
    ) -> InstalledUpdateApp {
        InstalledUpdateApp(
            url: URL(filePath: "/Applications/Editor.app"), bundleID: "com.example.Editor", name: "Editor",
            version: version, build: build, isAppStore: store, isHomebrew: brew, feedURL: URL(string: feed)
        )
    }

    static func row(
        _ id: String = "test", source: UpdateSourceID = .npm, keys: Set<String> = []
    ) -> AvailableUpdate {
        AvailableUpdate(
            id: id, source: source, name: "Package", installedVersion: "1", latestVersion: "2",
            action: .command(argv: ["/test/update"], needsTerminal: false), deduplicationKeys: keys
        )
    }
}

actor UpdateTestRunner: ProcessRunning {
    struct Call: Equatable, Sendable {
        let executable: String
        let arguments: [String]
        let timeout: TimeInterval
    }

    var calls: [Call] = []
    var outputs: [String: ProcessOutput]
    var failure: ProcessRunnerError?
    let delay: TimeInterval

    init(outputs: [String: ProcessOutput] = [:], failure: ProcessRunnerError? = nil, delay: TimeInterval = 0) {
        self.outputs = outputs
        self.failure = failure
        self.delay = delay
    }

    func run(_ executable: String, arguments: [String], timeout: TimeInterval) async throws -> ProcessOutput {
        calls.append(Call(executable: executable, arguments: arguments, timeout: timeout))
        if delay > 0 {
            // Deliberately ignores task cancellation to exercise the store's independent deadline.
            await withCheckedContinuation { continuation in
                DispatchQueue.global().asyncAfter(deadline: .now() + delay) { continuation.resume() }
            }
        }
        if let failure { throw failure }
        return outputs[executable] ?? ProcessOutput(status: 0, stdout: "", stderr: "")
    }

    func commands(timeout: TimeInterval = 2, installed: Set<String>) -> UpdateCommandReader {
        UpdateCommandReader(runner: self, timeout: timeout, resolve: { installed.contains($0) ? $0 : nil })
    }
}

actor UpdateTestHTTP: UpdateHTTPReading {
    struct Request: Sendable { let url: URL; let timeout: TimeInterval }
    var requests: [Request] = []
    let data: Data
    let responses: [String: Data]
    let failure: UpdateError?

    init(data: Data = Data(), responses: [String: Data] = [:], failure: UpdateError? = nil) {
        self.data = data
        self.responses = responses
        self.failure = failure
    }

    func get(_ url: URL, timeout: TimeInterval) async throws -> Data {
        requests.append(Request(url: url, timeout: timeout))
        if let failure { throw failure }
        return responses[url.absoluteString] ?? data
    }
}

struct UpdateTestCatalog: UpdateAppReading {
    let entries: [InstalledUpdateApp]
    func apps() -> [InstalledUpdateApp] { entries }
}

struct UpdateTestSource: UpdateSource {
    let id: UpdateSourceID
    var timeout: TimeInterval = 2
    let operation: @Sendable () async throws -> [AvailableUpdate]
    func check() async throws -> [AvailableUpdate] { try await operation() }
}
