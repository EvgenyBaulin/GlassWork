import Foundation
@testable import GlassWorkCore
import Testing

struct UpdateDedupTests {
    @Test func precedenceDoesNotDependOnCompletionOrder() {
        let brew = UpdateFixture.row("brew:formula:compiler", source: .homebrew, keys: ["package:npm:compiler"])
        let npm = UpdateFixture.row("npm:compiler", keys: ["package:npm:compiler"])
        #expect(AvailableUpdate.deduplicated([npm, brew]) == [brew])
        #expect(AvailableUpdate.deduplicated([brew, npm]) == [brew])
    }

    @Test func transitiveAliasesAndDistinctPackages() {
        let store = UpdateFixture.row("store:123", source: .appStore, keys: ["app:com.example.Editor"])
        let brew = UpdateFixture.row("brew:cask:editor", source: .homebrew, keys: ["brew:editor"])
        let sparkle = UpdateFixture.row(
            "app:com.example.Editor", source: .sparkle, keys: ["brew:editor", "app:com.example.Editor"]
        )
        let unrelated = UpdateFixture.row("npm:editor")
        #expect(AvailableUpdate.deduplicated([sparkle, brew, store, unrelated]) == [unrelated, store])
    }
}

private actor UpdateSequence {
    var count = 0
    let responses: [Result<[AvailableUpdate], any Error>]
    init(_ responses: [Result<[AvailableUpdate], any Error>]) { self.responses = responses }
    func next() throws -> [AvailableUpdate] {
        defer { count += 1 }
        return try responses[min(count, responses.count - 1)].get()
    }
}

private actor UpdateBarrier {
    var count = 0
    var first: CheckedContinuation<Void, Never>?
    func arrive() async {
        count += 1
        if count == 2 { first?.resume(); first = nil; return }
        await withCheckedContinuation { first = $0 }
    }
}

/// A process that ignores cancellation and runs until the test releases it.
private actor UpdateHeldRunner: ProcessRunning {
    private(set) var started = false
    private(set) var finished = false
    private var released = false
    private var continuation: CheckedContinuation<Void, Never>?

    func run(_: String, arguments _: [String], timeout _: TimeInterval) async throws -> ProcessOutput {
        started = true
        // Only reached when the store waits for the process: end the test with a failure instead of a hang.
        let safety = Task {
            try await Task.sleep(for: .seconds(300))
            release()
        }
        if !released { await withCheckedContinuation { continuation = $0 } }
        safety.cancel()
        finished = true
        return ProcessOutput(status: 0, stdout: "", stderr: "")
    }

    func release() {
        released = true
        continuation?.resume()
        continuation = nil
    }
}

private func updateIsOnMainThread() -> Bool { Thread.isMainThread }

@MainActor
struct UpdatesStoreTests {
    @Test func concurrentChecksRunOffMainThread() async {
        let barrier = UpdateBarrier()
        let sources: [any UpdateSource] = [UpdateSourceID.npm, .gems].map { id in
            UpdateTestSource(id: id) {
                #expect(!updateIsOnMainThread())
                await barrier.arrive()
                return [UpdateFixture.row(id.rawValue, source: id)]
            }
        }
        let store = UpdatesStore(sources: sources)
        await store.check()
        #expect(store.updates.count == 2)
        #expect(store.errorsBySource.isEmpty)
        #expect(store.lastCheckedBySource.count == 2)
        #expect(store.lastCheckDate != nil)
        #expect(!store.isChecking)
    }

    @Test func errorsRetainLastResultsAndSuccessClearsErrors() async {
        let row = UpdateFixture.row()
        let sequence = UpdateSequence([.success([row]), .failure(UpdateError.httpStatus(503)), .success([])])
        let source = UpdateTestSource(id: .npm) { try await sequence.next() }
        let store = UpdatesStore(sources: [source])
        await store.check()
        #expect(store.updates == [row])
        await store.check()
        #expect(store.updates == [row])
        #expect(store.errorsBySource[.npm] != nil)
        await store.check()
        #expect(store.updates.isEmpty)
        #expect(store.errorsBySource.isEmpty)
    }

    @Test func partialResultsSupplementLastKnownRows() async {
        let old = UpdateFixture.row("old")
        let fresh = UpdateFixture.row("fresh")
        let sequence = UpdateSequence([
            .success([old]), .failure(UpdateSourceFailure(updates: [fresh], messages: ["One feed failed"])),
        ])
        let store = UpdatesStore(sources: [UpdateTestSource(id: .npm) { try await sequence.next() }])
        await store.check()
        await store.check()
        #expect(Set(store.updates.map(\.id)) == ["old", "fresh"])
        #expect(store.errorsBySource[.npm] == "One feed failed")
    }

    @Test func deadlineDoesNotWaitForAnUncooperativeProcess() async {
        // No wall-clock bound: a loaded runner delays the store's resumption by many seconds. Instead the process
        // stays running until the test releases it, so a store that waited for it would see it finished.
        // A short deadline can expire before a starved worker even starts the process, so it is raised until it has.
        for timeout in [0.01, 1, 10, 60] {
            let runner = UpdateHeldRunner()
            let commands = UpdateCommandReader(runner: runner, timeout: 600, resolve: { $0 })
            let source = UpdateTestSource(id: .npm, timeout: timeout) {
                try await NPMUpdateSource(commands: commands).check()
            }
            let store = UpdatesStore(sources: [source, UpdateTestSource(id: .gems) { [] }])
            await store.check()
            let started = await runner.started
            #expect(await !runner.finished)
            #expect(store.errorsBySource[.npm] != nil)
            #expect(store.errorsBySource[.gems] == nil)
            #expect(!store.isChecking)
            await runner.release()
            if started { return }
        }
        Issue.record("The process never started before the deadline")
    }

    @Test func sixHourHookCanBePausedAndManualCheckStillRuns() async {
        let now = Date(timeIntervalSince1970: 100_000)
        let sequence = UpdateSequence([.success([])])
        let store = UpdatesStore(sources: [UpdateTestSource(id: .npm) { try await sequence.next() }], now: { now })
        store.isPaused = true
        await store.checkIfDue(at: now)
        #expect(await sequence.count < 1)
        await store.check()
        #expect(await sequence.count == 1)
        store.isPaused = false
        await store.checkIfDue(at: now.addingTimeInterval(6 * 60 * 60 - 1))
        #expect(await sequence.count == 1)
        await store.checkIfDue(at: now.addingTimeInterval(6 * 60 * 60))
        #expect(await sequence.count == 2)
    }

    @Test func cancelledChecksDoNotReplaceLastResults() async {
        let source = UpdateTestSource(id: .npm) {
            try await Task.sleep(for: .seconds(2))
            return [UpdateFixture.row()]
        }
        let store = UpdatesStore(sources: [source])
        let task = Task { await store.check() }
        task.cancel()
        await task.value
        #expect(store.lastCheckDate == nil)
        #expect(store.resultsBySource.isEmpty)
        #expect(store.errorsBySource.isEmpty)
        #expect(!store.isChecking)
    }
}
