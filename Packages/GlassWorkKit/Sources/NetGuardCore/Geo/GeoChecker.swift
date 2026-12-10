import Foundation

public struct SourceOutcome: Equatable, Sendable {
    public let url: URL
    public let country: String?
    public let address: String?
    public let latency: Duration?
    public let failure: String?
}

public struct CountryResult: Equatable, Sendable {
    public let country: String?
    public let address: String?
    public let outcomes: [SourceOutcome]

    public init(country: String?, address: String?, outcomes: [SourceOutcome]) {
        self.country = country
        self.address = address
        self.outcomes = outcomes
    }
}

public struct GeoChecker: Sendable {
    private let fetcher: any HTTPFetching
    private let timeout: Duration

    public init(fetcher: any HTTPFetching, timeout: Duration = .seconds(5)) {
        self.fetcher = fetcher
        self.timeout = timeout
    }

    public func check(_ sources: [IPSource]) async -> CountryResult {
        let enabled = sources.filter(\.enabled)
        let outcomes = await withTaskGroup(of: (Int, SourceOutcome).self) { group in
            for (i, source) in enabled.enumerated() {
                group.addTask { await (i, query(source)) }
            }
            var all: [(Int, SourceOutcome)] = []
            for await outcome in group {
                all.append(outcome)
            }
            return all.sorted { $0.0 < $1.0 }.map(\.1)
        }

        let address = outcomes.compactMap(\.address).first
        var counts: [String: Int] = [:]
        for countryCode in outcomes.compactMap(\.country) {
            counts[countryCode, default: 0] += 1
        }
        let needed = enabled.count == 1 ? 1 : 2
        let winners = counts.filter { $0.value >= needed }
        // Ambiguous (e.g. 2 vs 2) is treated as no consensus.
        let country = winners.count == 1 ? winners.first?.key : nil
        return CountryResult(country: country, address: address, outcomes: outcomes)
    }

    private func query(_ source: IPSource) async -> SourceOutcome {
        let clock = ContinuousClock()
        let start = clock.now
        let fetcher = fetcher, timeout = timeout, url = source.url
        let fetched: (body: Data, status: Int)? = await withTaskGroup(of: (body: Data, status: Int)?.self) { group in
            group.addTask { try? await fetcher.get(url, timeout: timeout) }
            group.addTask { try? await Task.sleep(for: timeout); return nil }
            let first = await group.next()
            group.cancelAll()
            return first.flatMap(\.self)
        }
        let latency = clock.now - start
        func fail(_ why: String) -> SourceOutcome {
            SourceOutcome(url: url, country: nil, address: nil, latency: nil, failure: why)
        }
        guard let fetched else { return fail("timeout or network error") }
        guard (200 ..< 300).contains(fetched.status) else { return fail("HTTP status \(fetched.status)") }
        let parsed = SourceParser.parse(fetched.body, as: source.parser)
        guard parsed.country != nil else { return fail("unparseable response") }
        return SourceOutcome(url: url, country: parsed.country, address: parsed.address, latency: latency, failure: nil)
    }
}
