import Foundation
@testable import GlassWorkCore
import Synchronization
import Testing

private final class UpdateCountingCatalog: UpdateAppReading {
    let enumerations = Mutex(0)
    let entries: [InstalledUpdateApp]
    init(_ entries: [InstalledUpdateApp]) { self.entries = entries }
    func apps() -> [InstalledUpdateApp] {
        enumerations.withLock { $0 += 1 }
        return entries
    }
}

private actor UpdateOverlap {
    var active: Set<UpdateSourceID> = []
    var maximum = 0
    var visited: Set<UpdateSourceID> = []
    var held: [CheckedContinuation<Void, Never>] = []
    var waiting: CheckedContinuation<Void, Never>?

    func enter(_ id: UpdateSourceID, hold: Bool = false) async {
        active.insert(id)
        visited.insert(id)
        maximum = max(maximum, active.count)
        #expect(active.count <= 2)
        #expect(!active.isSuperset(of: [.appStore, .sparkle, .homebrew]))
        if active.count == 2 { waiting?.resume(); waiting = nil }
        if hold { await withCheckedContinuation { held.append($0) } }
    }

    func leave(_ id: UpdateSourceID) { active.remove(id) }
    func waitForTwo() async {
        if active.count == 2 { return }
        await withCheckedContinuation { waiting = $0 }
    }

    func release() {
        held.forEach { $0.resume() }
        held = []
    }
}

@MainActor
struct UpdateResourceTests {
    @Test func atMostTwoSourcesRunIncludingHeavySources() async {
        let overlap = UpdateOverlap()
        let sources = UpdateSourceID.allCases.map { id in
            UpdateTestSource(id: id) {
                await overlap.enter(id)
                try await Task.sleep(for: .milliseconds(20))
                await overlap.leave(id)
                return []
            }
        }
        let store = UpdatesStore(sources: sources)
        await store.check()
        #expect(await overlap.maximum == 2)
        #expect(await overlap.visited == Set(UpdateSourceID.allCases))
        #expect(store.errorsBySource.isEmpty)
    }

    @Test func cancelledWorkersKeepTheirSlotsAcrossChecksUntilTheyExit() async {
        let overlap = UpdateOverlap()
        let sources = UpdateSourceID.allCases.map { id in
            UpdateTestSource(id: id, timeout: 0.1) {
                await overlap.enter(id, hold: true)
                await overlap.leave(id)
                return []
            }
        }
        let store = UpdatesStore(sources: sources)
        let checking = Task { await store.check() }
        await overlap.waitForTwo()
        checking.cancel()
        await checking.value
        await store.check()
        #expect(await overlap.maximum == 2)
        #expect(await overlap.visited.count == 2)
        await overlap.release()
    }

    @Test func catalogIsEnumeratedOncePerCheckAndRefreshedBetweenChecks() async throws {
        let catalog = UpdateCountingCatalog([UpdateFixture.app(store: true), UpdateFixture.app()])
        let runner = UpdateTestRunner()
        let commands = await runner.commands(installed: [])
        let http = try UpdateTestHTTP(
            data: UpdateFixture.data("store-lookup.json"),
            responses: ["https://example.com/appcast.xml": UpdateFixture.data("appcast.xml")]
        )
        let store = UpdatesStore(sources: [
            AppStoreUpdateSource(commands: commands, http: http, catalog: catalog),
            SparkleUpdateSource(catalog: catalog, http: http),
        ])
        for expected in 1 ... 2 {
            await store.check()
            #expect(catalog.enumerations.withLock { $0 } == expected)
            #expect(store.errorsBySource.isEmpty)
            #expect(store.resultsBySource[.appStore]?.count == 1)
            #expect(store.resultsBySource[.sparkle]?.count == 1)
        }
        #expect(await http.requests.count == 4)
    }

    @Test func catalogIsLazyWhenOnlyCommandSourcesRun() async {
        let catalog = UpdateCountingCatalog([])
        let runner = UpdateTestRunner()
        let commands = await runner.commands(installed: [])
        let store = UpdatesStore(sources: UpdateSources.base(commands: commands, catalog: catalog))
        await store.check(only: [.npm, .homebrew])
        #expect(catalog.enumerations.withLock { $0 } == 0)
    }

    @Test func allDefaultHTTPClientsReuseOneEphemeralSession() throws {
        let first = UpdateHTTPClient()
        let second = UpdateHTTPClient()
        #expect(first.session === second.session)
        #expect(first.session.configuration.httpMaximumConnectionsPerHost == 2)
        #expect(first.session.configuration.urlCache == nil)
        #expect(first.session.configuration.httpCookieStorage == nil)
        let sources = UpdateSources.base()
        let storeHTTP = sources.compactMap { ($0 as? AppStoreUpdateSource)?.http as? UpdateHTTPClient }
        let sparkleHTTP = sources.compactMap { ($0 as? SparkleUpdateSource)?.http as? UpdateHTTPClient }
        let pipxHTTP = sources.compactMap { ($0 as? PipxUpdateSource)?.http as? UpdateHTTPClient }
        #expect(try #require(storeHTTP.first).session === first.session)
        #expect(try #require(sparkleHTTP.first).session === first.session)
        #expect(try #require(pipxHTTP.first).session === first.session)
    }
}
