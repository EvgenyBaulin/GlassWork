import Foundation
@testable import GlassWorkCore
import Testing

struct UpdateBatchTests {
    @Test func boundedBatchesRotateAndRetainOnlyLiveObservations() async {
        let cache = UpdateBatchCache()
        #expect(await cache.select(["one", "two", "three"], limit: 2) == ["one", "two"])
        let one = UpdateFixture.row("one")
        let two = UpdateFixture.row("two")
        #expect(await cache.record(["one": [one], "two": [two]]) == [one, two])
        #expect(await cache.select(["one", "two", "three"], limit: 2) == ["three", "one"])
        // A successful check with no update clears one; an unobserved item retains its row.
        #expect(await cache.record(["one": []]) == [two])
        _ = await cache.select(["one", "three"], limit: 1)
        #expect(await cache.record([:]).isEmpty)
        #expect(await cache.select([], limit: 2).isEmpty)
        #expect(await cache.select(["one"], limit: 0).isEmpty)
    }

    @Test func sparkleCoversLaterAppsOnSubsequentChecks() async throws {
        let first = UpdateFixture.app()
        let second = InstalledUpdateApp(
            url: URL(filePath: "/Applications/Another.app"), bundleID: "com.example.Another", name: "Another",
            version: first.version, build: first.build, feedURL: first.feedURL
        )
        let http = try UpdateTestHTTP(data: UpdateFixture.data("appcast.xml"))
        let source = SparkleUpdateSource(
            catalog: UpdateTestCatalog(entries: [first, second]), http: http, requestLimit: 1
        )
        #expect(try await source.check().count == 1)
        #expect(try await source.check().count == 2)
        #expect(await http.requests.count == 2)
    }
}
