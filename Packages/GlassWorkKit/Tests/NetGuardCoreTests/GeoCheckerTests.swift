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
        case .hang: try await Task.sleep(for: .seconds(3600)); return (Data(), 200)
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

    @Test func dissentingSourceMeansNoConsensus() async {
        let fetcher = FakeFetcher(replies: [
            "https://s1.test/": .ok("DE"),
            "https://s2.test/": .ok("DE"),
            "https://s3.test/": .ok("NL"),
        ])
        let result = await GeoChecker(fetcher: fetcher).check([src(1), src(2), src(3)])
        #expect(result.country == nil)
        #expect(result.reportedCountries == ["DE", "NL"])
    }

    @Test func twoOfThreeAgreeingWithOneFailedIsEnough() async {
        let fetcher = FakeFetcher(replies: ["https://s1.test/": .ok("DE"), "https://s3.test/": .ok("DE")])
        #expect(await GeoChecker(fetcher: fetcher).check([src(1), src(2), src(3)]).country == "DE")
    }

    /// A lane that answers by family: `ipv4Lane` and `ipv6Lane` replies per URL.
    private func lane(_ family: IPFamily, _ replies: [String: String]) -> GeoLane {
        GeoLane(family: family) { url, _ in
            guard let body = replies[url.absoluteString] else { throw FakeFetcher.Boom() }
            return (Data(body.utf8), 200)
        }
    }

    @Test func bothFamiliesMustAgree() async {
        let ipv4Lane = lane(.ipv4, ["https://s1.test/": "NL", "https://s2.test/": "NL"])
        let sameV6 = lane(.ipv6, ["https://s1.test/": "NL", "https://s2.test/": "NL"])
        let directV6 = lane(.ipv6, ["https://s1.test/": "RU", "https://s2.test/": "RU"])
        #expect(await GeoChecker(lanes: [ipv4Lane, sameV6]).check([src(1), src(2)]).country == "NL")
        // A VPN that tunnels only IPv4: IPv6 leaves directly.
        let leak = await GeoChecker(lanes: [ipv4Lane, directV6]).check([src(1), src(2)])
        #expect(leak.country == nil)
        #expect(leak.reportedCountries.contains("RU"))
    }

    @Test func familyWithoutAnswersIsUnknown() async {
        let ipv4Lane = lane(.ipv4, ["https://s1.test/": "NL", "https://s2.test/": "NL"])
        let silentV6 = lane(.ipv6, [:])
        #expect(await GeoChecker(lanes: [ipv4Lane, silentV6]).check([src(1), src(2)]).country == nil)
        // One answer over IPv6 is enough when the total reaches two.
        let oneV6 = lane(.ipv6, ["https://s2.test/": "NL"])
        #expect(await GeoChecker(lanes: [ipv4Lane, oneV6]).check([src(1), src(2)]).country == "NL")
    }

    @Test func addressPrefersIPv4() async {
        let ipv4Lane = lane(.ipv4, ["https://s1.test/": "fl=1\nip=1.2.3.4\nloc=NL\n"])
        let ipv6Lane = lane(.ipv6, ["https://s1.test/": "fl=1\nip=2001:db8::1\nloc=NL\n"])
        let result = await GeoChecker(lanes: [ipv6Lane, ipv4Lane]).check([src(1, .cloudflareTrace)])
        #expect(result.address == "1.2.3.4")
        #expect(result.outcomes.map(\.family) == [.ipv6, .ipv4])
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

    @Test func singleSourceIsNeverEnough() async {
        let fetcher = FakeFetcher(replies: ["https://s1.test/": .ok("DE")])
        #expect(await GeoChecker(fetcher: fetcher).check([src(1)]).country == nil)
        // Not even when it answers over both IP families.
        let both = [
            GeoLane(family: .ipv4) { _, _ in (Data("DE".utf8), 200) },
            GeoLane(family: .ipv6) { _, _ in (Data("DE".utf8), 200) },
        ]
        #expect(await GeoChecker(lanes: both).check([src(1)]).country == nil)
    }

    @Test func disabledSourcesIgnored() async {
        let fetcher = FakeFetcher(replies: [
            "https://s1.test/": .ok("DE"),
            "https://s2.test/": .ok("NL"),
            "https://s3.test/": .ok("DE"),
        ])
        let result = await GeoChecker(fetcher: fetcher).check([src(1), src(2, enabled: false), src(3)])
        #expect(result.country == "DE"); #expect(result.outcomes.count == 2)
    }

    @Test func ipTakenFromAnySource() async {
        let fetcher = FakeFetcher(replies: [
            "https://s1.test/": .ok("DE"),
            "https://s2.test/": .ok("fl=1\nip=9.9.9.9\nloc=DE\n"),
        ])
        let result = await GeoChecker(fetcher: fetcher).check([src(1), src(2, .cloudflareTrace)])
        #expect(result.address == "9.9.9.9"); #expect(result.country == "DE")
    }

    /// The hanging source would block for an hour, so finishing inside the time limit proves it was abandoned;
    /// no tight wall-clock bound is asserted, because a loaded runner can stretch the grace period.
    @Test(.timeLimit(.minutes(1))) func timeoutIsFailure() async {
        let fetcher = FakeFetcher(replies: [
            "https://s1.test/": .hang,
            "https://s2.test/": .ok("DE"),
            "https://s3.test/": .ok("DE"),
        ])
        let result = await GeoChecker(fetcher: fetcher, timeout: .milliseconds(50)).check([src(1), src(2), src(3)])
        #expect(result.country == "DE")
        #expect(result.outcomes.first { $0.url.host == "s1.test" }?.failure != nil)
    }
}

struct GeoCheckerOptionalLaneTests {
    private func lane(_ family: IPFamily?, required: Bool = true, _ replies: [String: String]) -> GeoLane {
        GeoLane(family: family, required: required) { url, _ in
            guard let body = replies[url.absoluteString] else { throw URLError(.cannotConnectToHost) }
            return (Data(body.utf8), 200)
        }
    }

    private let sources = [
        IPSource(url: URL(string: "https://s1.test/")!, parser: .plainText),
        IPSource(url: URL(string: "https://s2.test/")!, parser: .plainText),
    ]

    @Test func proxyLaneDoesNotReplaceTheDirectPath() async {
        let direct = lane(.ipv4, ["https://s1.test/": "RU", "https://s2.test/": "RU"])
        let proxy = lane(nil, ["https://s1.test/": "NL", "https://s2.test/": "NL"])
        let result = await GeoChecker(lanes: [direct, proxy]).check(sources)
        #expect(result.country == nil)
        #expect(result.reportedCountries == ["RU", "NL"])
    }

    @Test func proxyOnlyNetworkIsUnknownUnlessDeclared() async {
        let proxy = lane(nil, ["https://s1.test/": "NL", "https://s2.test/": "NL"])
        let unreachable = lane(.ipv4, [:])
        #expect(await GeoChecker(lanes: [unreachable, proxy]).check(sources).country == nil)
        let optional = lane(.ipv4, required: false, [:])
        #expect(await GeoChecker(lanes: [optional, proxy]).check(sources).country == "NL")
        // An optional lane that answers must still agree.
        let disagreeing = lane(.ipv4, required: false, ["https://s1.test/": "RU"])
        #expect(await GeoChecker(lanes: [disagreeing, proxy]).check(sources).country == nil)
    }

    private func disconnected(_ family: IPFamily?) -> GeoLane {
        GeoLane(family: family) { _, _ in throw GeoNoConnection() }
    }

    /// IPv4 reaches the sources and names an allowed country, IPv6 reaches none of them: the country is
    /// unknown, never confirmed, since IPv6 could still carry traffic elsewhere ("pause when unknown"
    /// decides). The unreachable lane is reported so the panel can say why.
    @Test func familyThatCannotConnectLeavesTheCountryUnknown() async {
        let direct = lane(.ipv4, ["https://s1.test/": "DE", "https://s2.test/": "DE"])
        let result = await GeoChecker(lanes: [direct, disconnected(.ipv6)]).check(sources)
        #expect(result.country == nil)
        #expect(result.unreachable == [.ipv6])
        #expect(result.reportedCountries == ["DE"])
    }

    /// Any failure of a configured lane (no connection, TLS, timeout) leaves the country unknown.
    @Test func everyFailureOfALaneLeavesTheCountryUnknown() async {
        let direct = lane(.ipv4, ["https://s1.test/": "DE", "https://s2.test/": "DE"])
        let mixed = GeoLane(family: .ipv6) { url, _ in
            if url.host() == "s1.test" {
                throw GeoNoConnection()
            }
            throw URLError(.secureConnectionFailed)
        }
        let result = await GeoChecker(lanes: [direct, mixed]).check(sources)
        #expect(result.country == nil)
        #expect(result.unreachable.isEmpty)
    }

    @Test func noDirectConnectionAtAllIsUnknown() async {
        let proxy = lane(nil, ["https://s1.test/": "NL", "https://s2.test/": "NL"])
        let result = await GeoChecker(lanes: [disconnected(.ipv4), disconnected(.ipv6), proxy]).check(sources)
        #expect(result.country == nil)
        #expect(result.unreachable == [.ipv4, .ipv6])
    }

    /// A configured proxy that cannot be reached leaves the country unknown.
    @Test func proxyLaneThatCannotConnectLeavesTheCountryUnknown() async {
        let direct = lane(.ipv4, ["https://s1.test/": "DE", "https://s2.test/": "DE"])
        let result = await GeoChecker(lanes: [direct, disconnected(nil)]).check(sources)
        #expect(result.country == nil)
        #expect(result.unreachable == [nil])
    }

    /// Every lane answering the same allowed country still confirms it.
    @Test func allLanesAgreeingConfirm() async {
        let direct = lane(.ipv4, ["https://s1.test/": "DE", "https://s2.test/": "DE"])
        let six = lane(.ipv6, ["https://s1.test/": "DE", "https://s2.test/": "DE"])
        let result = await GeoChecker(lanes: [direct, six]).check(sources)
        #expect(result.country == "DE")
        #expect(result.unreachable.isEmpty)
    }
}
