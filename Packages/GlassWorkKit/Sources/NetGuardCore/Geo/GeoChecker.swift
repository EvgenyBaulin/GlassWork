import Foundation

public struct SourceOutcome: Equatable, Sendable {
    public let url: URL
    public let country: String?
    public let address: String?
    public let latency: Duration?
    public let failure: String?
    /// The IP family the request was forced to; nil when the system chose.
    public var family: IPFamily?
}

public struct CountryResult: Equatable, Sendable {
    /// The country every responding source agreed on, or nil (no consensus, too few answers, a family
    /// without answers).
    public let country: String?
    public let address: String?
    public let outcomes: [SourceOutcome]

    public init(country: String?, address: String?, outcomes: [SourceOutcome]) {
        self.country = country
        self.address = address
        self.outcomes = outcomes
    }

    /// Every country any source reported, in source order, without duplicates.
    public var reportedCountries: [String] {
        var seen = Set<String>()
        return outcomes.compactMap(\.country).filter { seen.insert($0).inserted }
    }
}

/// One way of reaching the sources: a forced IP family, or whatever the system picks (nil, e.g. through
/// a proxy). A `required` lane must get an answer; an optional one only has to agree when it answers.
public struct GeoLane: Sendable {
    public let family: IPFamily?
    public let required: Bool
    public let fetch: @Sendable (URL, Duration) async throws -> (body: Data, status: Int)

    public init(
        family: IPFamily?,
        required: Bool = true,
        fetch: @escaping @Sendable (URL, Duration) async throws -> (body: Data, status: Int)
    ) {
        self.family = family
        self.required = required
        self.fetch = fetch
    }
}

public struct GeoChecker: Sendable {
    private let lanes: [GeoLane]
    private let timeout: Duration

    public init(fetcher: any HTTPFetching, timeout: Duration = .seconds(5)) {
        lanes = [GeoLane(family: nil) { try await fetcher.get($0, timeout: $1) }]
        self.timeout = timeout
    }

    /// Every lane asks every enabled source; all must agree (see `consensus`).
    public init(lanes: [GeoLane], timeout: Duration = .seconds(5)) {
        self.lanes = lanes
        self.timeout = timeout
    }

    public func check(_ sources: [IPSource]) async -> CountryResult {
        let enabled = sources.filter(\.enabled)
        let jobs = lanes.flatMap { lane in enabled.map { (lane, $0) } }
        let outcomes = await withTaskGroup(of: (Int, SourceOutcome).self) { group in
            for (i, job) in jobs.enumerated() {
                group.addTask { await (i, query(job.1, lane: job.0)) }
            }
            var all: [(Int, SourceOutcome)] = []
            for await outcome in group {
                all.append(outcome)
            }
            return all.sorted { $0.0 < $1.0 }.map(\.1)
        }
        let address = outcomes.first { $0.family != .ipv6 && $0.address != nil }?.address
            ?? outcomes.compactMap(\.address).first
        let required = lanes.filter(\.required).map(\.family)
        let country = Self.consensus(outcomes, sourceCount: enabled.count, families: required)
        return CountryResult(country: country, address: address, outcomes: outcomes)
    }

    /// Different sources that must answer before a country counts: one source alone cannot confirm it.
    public static let minimumSources = 2

    /// A country only when every responding source names the same one, at least `minimumSources` different
    /// sources answered, and every lane (IP family) got at least one answer. Any disagreement, within a
    /// family or between lanes, gives nil.
    static func consensus(_ outcomes: [SourceOutcome], sourceCount _: Int, families: [IPFamily?]) -> String? {
        let answered = outcomes.filter { $0.country != nil }
        let answers = answered.compactMap(\.country)
        guard let first = answers.first, answers.allSatisfy({ $0 == first }),
              Set(answered.map(\.url)).count >= minimumSources
        else { return nil }
        for family in families where !outcomes.contains(where: { $0.family == family && $0.country != nil }) {
            return nil
        }
        return first
    }

    private func query(_ source: IPSource, lane: GeoLane) async -> SourceOutcome {
        let clock = ContinuousClock()
        let start = clock.now
        let fetch = lane.fetch, timeout = timeout, url = source.url
        let fetched: (body: Data, status: Int)? = await withTaskGroup(of: (body: Data, status: Int)?.self) { group in
            group.addTask { try? await fetch(url, timeout) }
            group.addTask { try? await Task.sleep(for: timeout); return nil }
            let first = await group.next()
            group.cancelAll()
            return first.flatMap(\.self)
        }
        let latency = clock.now - start
        func fail(_ why: String) -> SourceOutcome {
            SourceOutcome(url: url, country: nil, address: nil, latency: nil, failure: why, family: lane.family)
        }
        guard let fetched else { return fail("timeout or network error") }
        guard (200 ..< 300).contains(fetched.status) else { return fail("HTTP status \(fetched.status)") }
        let parsed = SourceParser.parse(fetched.body, as: source.parser)
        guard parsed.country != nil else { return fail("unparseable response") }
        return SourceOutcome(
            url: url, country: parsed.country, address: parsed.address, latency: latency, failure: nil,
            family: lane.family
        )
    }
}
