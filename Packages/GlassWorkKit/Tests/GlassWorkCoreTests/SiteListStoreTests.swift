import Foundation
@testable import GlassWorkCore
import NetGuardCore
import os
import Testing

/// Serves canned answers and records the requests it got.
private actor StubFetcher: NetGuardCore.HTTPFetching {
    struct Answer {
        var status = 200
        var body = ""
        var etag: String?
        var lastModified: String?
        var fail = false
    }

    struct Request: Equatable {
        var name: String
        var headers: [String: String]
    }

    var answers: [String: Answer]
    private(set) var requests: [Request] = []

    init(_ answers: [String: Answer]) {
        self.answers = answers
    }

    func set(_ name: String, _ answer: Answer) {
        answers[name] = answer
    }

    func requests(for name: String) -> [Request] {
        requests.filter { $0.name == name }
    }

    func get(_ url: URL, timeout: Duration) async throws -> (body: Data, status: Int) {
        let reply = try await get(url, headers: [:], timeout: timeout)
        return (reply.body, reply.status)
    }

    func get(_ url: URL, headers: [String: String], timeout _: Duration) async throws -> HTTPReply {
        let name = url.lastPathComponent
        requests.append(Request(name: name, headers: headers))
        guard let answer = answers[name], !answer.fail else { throw URLError(.notConnectedToInternet) }
        return HTTPReply(
            body: Data(answer.body.utf8), status: answer.status, etag: answer.etag, lastModified: answer.lastModified
        )
    }
}

private final class Clock: Sendable {
    private let value = OSAllocatedUnfairLock(initialState: Date(timeIntervalSince1970: 1_800_000_000))
    var now: Date {
        value.withLock { $0 }
    }

    func advance(_ seconds: TimeInterval) {
        value.withLock { $0 = $0.addingTimeInterval(seconds) }
    }
}

private func tempDirectory() -> URL {
    FileManager.default.temporaryDirectory.appending(path: "gw-lists-\(UUID().uuidString)")
}

private func ref(_ name: String) -> SiteListReference {
    SiteListReference(name: name)
}

private func ok(_ body: String, etag: String? = nil) -> StubFetcher.Answer {
    StubFetcher.Answer(body: body, etag: etag)
}

@MainActor
struct SiteListStoreTests {
    private func makeStore(
        _ fetcher: StubFetcher, directory: URL = tempDirectory(), clock: Clock = Clock()
    ) -> SiteListStore {
        SiteListStore(directory: directory, fetcher: fetcher, now: { clock.now })
    }

    @Test func downloadsAListAndItsIncludes() async {
        let fetcher = StubFetcher([
            "top": ok("top.com\ninclude:inner", etag: "\"1\""),
            "inner": ok("inner.com @ads\ninclude:top"), // a cycle
        ])
        let store = makeStore(fetcher)
        var changes = 0
        store.onChange = { changes += 1 }

        await store.refresh([ref("top")])

        #expect(store.isDownloaded("top") && store.isDownloaded("inner"))
        #expect(store.expansions(forRules: "geosite:top")["geosite:top"] == ["domain:top.com", "domain:inner.com"])
        #expect(store.expansions(forRules: "geosite:top@ads")["geosite:top@ads"] == ["domain:inner.com"])
        #expect(store.info(for: "top").entryCount == 2)
        #expect(changes == 1)
        #expect(await fetcher.requests.count == 2)
    }

    @Test func onlyAnAbsentListMakesTheDomainsUnknown() async {
        let store = makeStore(StubFetcher(["top": ok("top.com\ninclude:inner")]))
        #expect(store.incompleteExpansion(forRules: "geosite:top"))
        // The include cannot be fetched: its domains stay unknown.
        await store.refresh([ref("top")])
        #expect(store.incompleteExpansion(forRules: "geosite:top"))
        #expect(!store.incompleteExpansion(forRules: "domain:a.com"))

        let whole = makeStore(StubFetcher(["top": ok("top.com")]))
        await whole.refresh([ref("top")])
        #expect(!whole.incompleteExpansion(forRules: "geosite:top\ngeosite:top@ads"))
    }

    @Test func secondRefreshIsConditionalAndAnswer304KeepsTheData() async {
        let fetcher = StubFetcher(["a": StubFetcher.Answer(
            body: "a.com",
            etag: "\"v1\"",
            lastModified: "Mon, 01 Jan 2026 00:00:00 GMT"
        )])
        let clock = Clock()
        let store = makeStore(fetcher, clock: clock)
        var changes = 0
        store.onChange = { changes += 1 }
        await store.refresh([ref("a")])
        let first = store.info(for: "a").checkedAt

        clock.advance(600)
        await fetcher.set("a", StubFetcher.Answer(status: 304))
        await store.refresh([ref("a")])

        let second = await fetcher.requests(for: "a")[1]
        #expect(second.headers["If-None-Match"] == "\"v1\"")
        #expect(second.headers["If-Modified-Since"] == "Mon, 01 Jan 2026 00:00:00 GMT")
        #expect(store.expansions(forRules: "geosite:a")["geosite:a"] == ["domain:a.com"])
        #expect(store.info(for: "a").checkedAt == first?.addingTimeInterval(600))
        #expect(changes == 1)
    }

    @Test func changedContentReplacesTheListAndNotifies() async {
        let fetcher = StubFetcher(["a": ok("a.com", etag: "\"v1\"")])
        let store = makeStore(fetcher)
        await store.refresh([ref("a")])
        var changes = 0
        store.onChange = { changes += 1 }

        await fetcher.set("a", ok("a.com\nb.com", etag: "\"v2\""))
        await store.refresh([ref("a")])

        #expect(store.expansions(forRules: "geosite:a")["geosite:a"] == ["domain:a.com", "domain:b.com"])
        #expect(changes == 1)
    }

    @Test(arguments: [true, false])
    func failureKeepsTheLastGoodCopy(thrown: Bool) async {
        let fetcher = StubFetcher(["a": ok("a.com")])
        let store = makeStore(fetcher)
        await store.refresh([ref("a")])

        await fetcher.set("a", thrown ? .init(fail: true) : .init(status: 503, body: "oops"))
        await store.refresh([ref("a")])

        #expect(store.expansions(forRules: "geosite:a")["geosite:a"] == ["domain:a.com"])
        #expect(store.failedNames == ["a"])
        #expect(store.info(for: "a").failed)

        await fetcher.set("a", ok("a.com"))
        await store.refresh([ref("a")])
        #expect(store.failedNames.isEmpty)
    }

    @Test func emptyAnswerNeverReplacesAListWithContent() async {
        let fetcher = StubFetcher(["a": ok("a.com")])
        let store = makeStore(fetcher)
        await store.refresh([ref("a")])
        await fetcher.set("a", ok("# nothing\n"))
        await store.refresh([ref("a")])
        #expect(store.expansions(forRules: "geosite:a")["geosite:a"] == ["domain:a.com"])
    }

    @Test func aListNeverDownloadedContributesNothingAndSaysSo() async {
        let fetcher = StubFetcher([:]) // every request fails
        let store = makeStore(fetcher)
        await store.refresh([ref("a")])

        #expect(!store.isDownloaded("a"))
        #expect(store.expansions(forRules: "geosite:a")["geosite:a"] == [])
        #expect(store.info(for: "a") == SiteListStore.Info(checkedAt: nil, entryCount: nil, failed: true))
        #expect(store.missingReferences(in: "geosite:a\ndomain:x.com").map(\.name) == ["a"])
    }

    @Test func oversizedAnswerIsRejected() async {
        let big = String(repeating: "a.com\n", count: SiteListStore.maxFileBytes / 5)
        let store = makeStore(StubFetcher(["a": ok(big)]))
        await store.refresh([ref("a")])
        #expect(!store.isDownloaded("a"))
    }

    @Test func refreshStopsAfterSeveralNetworkErrorsInARow() async {
        let fetcher = StubFetcher([:])
        let store = makeStore(fetcher)
        await store.refresh((0 ..< 10).map { ref("l\($0)") })
        #expect(await fetcher.requests.count == SiteListStore.maxConsecutiveErrors)
    }

    @Test func unusedFilesAreRemovedFromDisk() async {
        let directory = tempDirectory()
        let fetcher = StubFetcher(["a": ok("a.com\ninclude:c"), "b": ok("b.com"), "c": ok("c.com")])
        let store = makeStore(fetcher, directory: directory)
        await store.refresh([ref("a"), ref("b")])
        let names = {
            (try? FileManager.default.contentsOfDirectory(atPath: directory.path).filter { $0.hasSuffix(".txt") }
                .sorted()) ?? []
        }
        #expect(names() == ["a.txt", "b.txt", "c.txt"])

        await store.refresh([ref("a")])

        #expect(names() == ["a.txt", "c.txt"]) // c is still included by a
        #expect(!store.isDownloaded("b"))
        await store.refresh([])
        #expect(names().isEmpty)
    }

    @Test func listsSurviveARestart() async {
        let directory = tempDirectory()
        let fetcher = StubFetcher(["a": ok("a.com", etag: "\"v1\"")])
        let first = makeStore(fetcher, directory: directory)
        await first.refresh([ref("a")])

        let second = makeStore(StubFetcher([:]), directory: directory)

        #expect(second.expansions(forRules: "geosite:a")["geosite:a"] == ["domain:a.com"])
        #expect(second.info(for: "a").checkedAt != nil)
    }

    @Test(arguments: ["", "a.com", "z.com\nb.com"])
    func damagedCachedListIsMissingAndFailsClosed(body: String) async throws {
        let directory = tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let fetcher = StubFetcher(["a": ok("a.com\nb.com", etag: "v1")])
        let first = makeStore(fetcher, directory: directory)
        await first.refresh([ref("a")])
        try Data(body.utf8).write(to: directory.appending(path: "a.txt"))
        let reopened = makeStore(StubFetcher([:]), directory: directory)
        #expect(!reopened.isDownloaded("a"))
        #expect(reopened.missingReferences(in: "geosite:a") == [ref("a")])
        #expect(reopened.incompleteExpansion(forRules: "geosite:a"))
        var settings = GuardSettings()
        settings.allowedCountries = ["DE"]
        settings.rulesText = "geosite:a"
        let coordinator = GuardCoordinator(
            settings: settings, checker: DisallowedCountry(), sink: DiscardSnapshots(), clock: ContinuousClock()
        )
        coordinator.setListRules(
            reopened.expansions(forRules: settings.rulesText),
            incomplete: reopened.incompleteExpansion(forRules: settings.rulesText)
        )
        coordinator.handle(.started)
        #expect(await coordinator.checkNow())
        let snapshot = try #require(coordinator.lastSnapshot)
        let now = Date()
        let decider = FlowDecider(snapshot: snapshot)
        for host in ["a.com", "b.com", "unrelated.test"] {
            #expect(decider.decide(
                FlowInfo(host: host, remoteIP: "203.0.113.5", remotePort: 443), now: now, appLastSeen: now
            ) == .drop)
        }
        // Failed refresh cannot make the damaged cache usable again.
        await reopened.refresh([ref("a")])
        #expect(reopened.incompleteExpansion(forRules: settings.rulesText))
    }

    @Test(arguments: [
        "", "not json",
        #"{"a":{"etag":"v0","lastModified":"yesterday","checkedAt":"2026-01-01T00:00:00Z"}}"#,
        #"{"a":{"etag":"v0","checkedAt":"2026-01-01T00:00:00Z","byteSize":5}}"#,
        #"{"a":{"etag":"v0","checkedAt":"2026-01-01T00:00:00Z","sha256":"hash"}}"#,
    ])
    func cacheWithoutIntegrityIsMissingAndRequestedUnconditionally(metadata: String) async throws {
        let directory = tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("a.com".utf8).write(to: directory.appending(path: "a.txt"))
        if !metadata.isEmpty {
            try Data(metadata.utf8).write(to: directory.appending(path: "_meta.json"))
        }
        let fetcher = StubFetcher(["a": .init(status: 304)])
        let store = makeStore(fetcher, directory: directory)
        #expect(!store.isDownloaded("a"))
        #expect(store.incompleteExpansion(forRules: "geosite:a"))
        #expect(store.missingReferences(in: "geosite:a") == [ref("a")])
        await store.refresh([ref("a")], onlyMissing: true)
        #expect(await fetcher.requests(for: "a").first?.headers == [:])
        #expect(!store.isDownloaded("a")) // An unsolicited 304 cannot validate the cache.
        await fetcher.set("a", ok("a.com\nb.com", etag: "v1"))
        await store.refresh([ref("a")])
        #expect(await fetcher.requests(for: "a").last?.headers == [:])
        #expect(makeStore(StubFetcher([:]), directory: directory).isDownloaded("a"))
        try Data("a.com".utf8).write(to: directory.appending(path: "a.txt"))
        #expect(!makeStore(StubFetcher([:]), directory: directory).isDownloaded("a"))
    }

    @Test func metadataWriteFailureLeavesTheDiskCacheMissing() async throws {
        let directory = tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        // A directory at the metadata destination makes its atomic write fail while lists can be saved.
        try FileManager.default.createDirectory(
            at: directory.appending(path: "_meta.json"), withIntermediateDirectories: true
        )
        let fetcher = StubFetcher(["a": ok("a.com", etag: "v1")])
        await makeStore(fetcher, directory: directory).refresh([ref("a")])
        #expect(try Data(contentsOf: directory.appending(path: "a.txt")) == Data("a.com".utf8))
        let reopened = makeStore(fetcher, directory: directory)
        #expect(!reopened.isDownloaded("a"))
        #expect(reopened.incompleteExpansion(forRules: "geosite:a"))
        await fetcher.set("a", .init(status: 304))
        await reopened.refresh([ref("a")])
        #expect(await fetcher.requests(for: "a").last?.headers == [:])
        #expect(!reopened.isDownloaded("a"))
    }

    @Test func onlyMissingSkipsListsAlreadyOnDisk() async {
        let fetcher = StubFetcher(["a": ok("a.com"), "b": ok("b.com")])
        let store = makeStore(fetcher)
        await store.refresh([ref("a")])
        await store.refresh([ref("a"), ref("b")], onlyMissing: true)
        #expect(await fetcher.requests(for: "a").count == 1)
        #expect(await fetcher.requests(for: "b").count == 1)
    }

    @Test func invalidNamesAreNeverRequested() async {
        let fetcher = StubFetcher([:])
        let store = makeStore(fetcher)
        await store.refresh([SiteListReference(name: "../x")])
        #expect(await fetcher.requests.isEmpty)
    }

    // MARK: Schedule

    @Test func nextDelayCountsFromTheLastAttempt() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(SiteListStore.nextDelay(lastAttempt: nil, minutes: 60, now: now) == .seconds(3600))
        #expect(SiteListStore
            .nextDelay(lastAttempt: now.addingTimeInterval(-600), minutes: 60, now: now) == .seconds(3000))
        // Shortening the interval below the time since the last attempt means: now (after a second).
        #expect(SiteListStore.nextDelay(lastAttempt: now.addingTimeInterval(-600), minutes: 5, now: now) == .seconds(1))
    }

    @Test func intervalChoicesAreTheOnesInTheSettings() {
        #expect(GuardSettings.listRefreshChoices == [1, 5, 30, 60, 720, 1440])
        #expect(GuardSettings.defaultListRefreshMinutes == 60)
    }

    @Test func scheduleRefreshesAfterTheIntervalAndFollowsIntervalChanges() async throws {
        let fetcher = StubFetcher(["a": ok("a.com")])
        let store = makeStore(fetcher)
        store.startSchedule(minutes: 1440) { [ref("a")] }
        store.setInterval(minutes: 1) // restarts the wait; 1 minute is far longer than this test
        try await Task.sleep(for: .milliseconds(50))
        #expect(await fetcher.requests.isEmpty)
        store.pause()
        store.stop()
    }

    // MARK: Catalog

    @Test func catalogKeepsValidBlobNamesOnly() async {
        let tree = """
        {"tree":[{"path":"google","type":"blob"},{"path":"Bad Name","type":"blob"},
        {"path":"sub","type":"tree"},{"path":"apple","type":"blob"}],"truncated":false}
        """
        let directory = tempDirectory()
        let fetcher = StubFetcher(["master:data": ok(tree)])
        let clock = Clock()
        let store = makeStore(fetcher, directory: directory, clock: clock)
        #expect(store.availableNames.contains("google")) // the bundled fallback

        await store.refreshCatalogIfOld()
        #expect(store.availableNames == ["apple", "google"])

        // Fresh for a day: no second request. A new store reads it from disk.
        await store.refreshCatalogIfOld()
        #expect(await fetcher.requests(for: "master:data").count == 1)
        #expect(makeStore(StubFetcher([:]), directory: directory, clock: clock).availableNames == ["apple", "google"])

        clock.advance(25 * 3600)
        await store.refreshCatalogIfOld()
        #expect(await fetcher.requests(for: "master:data").count == 2)
    }

    @Test func failedCatalogDownloadKeepsTheFallback() async {
        let store = makeStore(StubFetcher([:]))
        await store.refreshCatalog()
        #expect(store.availableNames == SiteListStore.fallbackNames.sorted())
    }
}

private struct DisallowedCountry: CountryChecking {
    func check() async -> CountryResult {
        CountryResult(country: "US", address: nil, outcomes: [])
    }
}

private struct DiscardSnapshots: SnapshotSink {
    func send(_: GuardSnapshot) async {}
}
