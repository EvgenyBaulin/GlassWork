import Foundation
@testable import NetGuardCore
import Testing

private struct FakeFetcher: HTTPFetching {
    enum Reply { case ok(String), status(Int, String), fail, hang }
    let replies: [String: Reply]
    struct Boom: Error {}
    func get(_ url: URL, timeout _: Duration) async throws -> (body: Data, status: Int) {
        switch replies[url.absoluteString] ?? .fail {
        case let .ok(body): return (Data(body.utf8), 200)
        case let .status(statusCode, body): return (Data(body.utf8), statusCode)
        case .fail: throw Boom()
        case .hang: try await Task.sleep(for: .seconds(30)); return (Data(), 200)
        }
    }
}

private func src(_ sourceNumber: Int, _ parser: IPSource.Parser = .plainText, enabled: Bool = true) -> IPSource {
    IPSource(url: URL(string: "https://s\(sourceNumber).test/")!, parser: parser, enabled: enabled)
}

struct GeoCheckerTests {
    @Test func parsesCloudflareTrace() {
        let result = SourceParser.parse(Data("fl=1\nip=95.165.12.88\nloc=RU\n".utf8), as: .cloudflareTrace)
        #expect(result.country == "RU"); #expect(result.address == "95.165.12.88")
    }

    @Test func parsesPlainText() {
        #expect(SourceParser.parse(Data("de\n".utf8), as: .plainText).country == "DE")
    }

    @Test func parsesJsonField() {
        let result = SourceParser.parse(Data(#"{"country":"NL","ip":"1.2.3.4"}"#.utf8), as: .jsonField("country"))
        #expect(result.country == "NL"); #expect(result.address == "1.2.3.4")
    }

    @Test func invalidCountryRejected() {
        #expect(SourceParser.parse(Data("<html>".utf8), as: .plainText).country == nil)
        #expect(SourceParser.parse(Data("D1".utf8), as: .plainText).country == nil)
    }

    @Test func htmlIsFailure() async {
        let fetcher = FakeFetcher(replies: ["https://s1.test/": .ok("<html><head>captive")])
        let result = await GeoChecker(fetcher: fetcher).check([src(1)])
        #expect(result.country == nil); #expect(result.outcomes[0].failure != nil)
    }

    @Test func badStatusIsFailure() async {
        for code in [302, 511] {
            let fetcher = FakeFetcher(replies: ["https://s1.test/": .status(code, "DE")])
            let result = await GeoChecker(fetcher: fetcher).check([src(1)])
            #expect(result.country == nil); #expect(result.outcomes[0].failure != nil)
        }
    }

    @Test func consensusTwoOfThree() async {
        let fetcher = FakeFetcher(replies: [
            "https://s1.test/": .ok("DE"),
            "https://s2.test/": .ok("DE"),
            "https://s3.test/": .ok("NL"),
        ])
        #expect(await GeoChecker(fetcher: fetcher).check([src(1), src(2), src(3)]).country == "DE")
    }

    @Test func noConsensus() async {
        let fetcher = FakeFetcher(replies: [
            "https://s1.test/": .ok("DE"),
            "https://s2.test/": .ok("NL"),
            "https://s3.test/": .fail,
        ])
        #expect(await GeoChecker(fetcher: fetcher).check([src(1), src(2), src(3)]).country == nil)
    }

    @Test func oneSucceededOfThreeIsNil() async {
        let fetcher = FakeFetcher(replies: ["https://s1.test/": .ok("DE")])
        #expect(await GeoChecker(fetcher: fetcher).check([src(1), src(2), src(3)]).country == nil)
    }

    @Test func singleSourceEnough() async {
        let fetcher = FakeFetcher(replies: ["https://s1.test/": .ok("DE")])
        #expect(await GeoChecker(fetcher: fetcher).check([src(1)]).country == "DE")
    }

    @Test func disabledSourcesIgnored() async {
        let fetcher = FakeFetcher(replies: [
            "https://s1.test/": .ok("DE"),
            "https://s2.test/": .ok("NL"),
            "https://s3.test/": .ok("NL"),
        ])
        let result = await GeoChecker(fetcher: fetcher).check([src(1), src(2, enabled: false), src(3, enabled: false)])
        #expect(result.country == "DE"); #expect(result.outcomes.count == 1)
    }

    @Test func ipTakenFromAnySource() async {
        let fetcher = FakeFetcher(replies: [
            "https://s1.test/": .ok("DE"),
            "https://s2.test/": .ok("fl=1\nip=9.9.9.9\nloc=DE\n"),
        ])
        let result = await GeoChecker(fetcher: fetcher).check([src(1), src(2, .cloudflareTrace)])
        #expect(result.address == "9.9.9.9"); #expect(result.country == "DE")
    }

    @Test func timeoutIsFailure() async {
        let fetcher = FakeFetcher(replies: [
            "https://s1.test/": .hang,
            "https://s2.test/": .ok("DE"),
            "https://s3.test/": .ok("DE"),
        ])
        let start = ContinuousClock.now
        let result = await GeoChecker(fetcher: fetcher, timeout: .milliseconds(50)).check([src(1), src(2), src(3)])
        #expect(ContinuousClock.now - start < .seconds(5))
        #expect(result.country == "DE")
        #expect(result.outcomes.first { $0.url.host == "s1.test" }?.failure != nil)
    }
}
