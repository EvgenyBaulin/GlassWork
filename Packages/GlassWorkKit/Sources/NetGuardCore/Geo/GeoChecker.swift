import Foundation

public struct SourceOutcome: Equatable, Sendable {
    public let url: URL
    public let country: String?
    public let address: String?
    public let latency: Duration?
    public let failure: String?
    /// The IP family the request was forced to; nil when the system chose.
    public var family: IPFamily?
    /// The request never got a connection (see `GeoNoConnection`).
    public var noConnection = false
}

/// Thrown by a lane's fetch when no connection to the source could be opened at all (no route, refused,
/// or nothing answered before the timeout). A lane that gets this from every source cannot carry traffic
/// either, so it is not required to answer, as long as another IP family connects directly.
public struct GeoNoConnection: Error, Equatable, Sendable {
    public init() {}
}

public struct CountryResult: Equatable, Sendable {
    /// The country every responding source agreed on, or nil (no consensus, too few answers, a family
    /// without answers).
    public let country: String?
    public let address: String?
    public let outcomes: [SourceOutcome]
    /// Lanes that could not connect to any source; nil stands for the proxy lane.
    public let unreachable: [IPFamily?]

    public init(country: String?, address: String?, outcomes: [SourceOutcome], unreachable: [IPFamily?] = []) {
        self.country = country
        self.address = address
        self.outcomes = outcomes
        self.unreachable = unreachable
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
        let unreachable = Self.unreachable(lanes.map(\.family), outcomes)
        // Excused only while a direct family is reachable: when no direct connection works at all, the
        // network is proxy-only, which has to be declared (the lanes then come in as optional).
        let directReached = lanes.contains { $0.family != nil && !unreachable.contains($0.family) }
        let excused = directReached ? unreachable : []
        let required = lanes.filter { $0.required && !excused.contains($0.family) }.map(\.family)
        let country = Self.consensus(outcomes, sourceCount: enabled.count, families: required)
        return CountryResult(country: country, address: address, outcomes: outcomes, unreachable: unreachable)
    }

    /// Lanes where every source failed without a connection.
    static func unreachable(_ families: [IPFamily?], _ outcomes: [SourceOutcome]) -> [IPFamily?] {
        families.filter { family in
            let lane = outcomes.filter { $0.family == family }
            return !lane.isEmpty && lane.allSatisfy(\.noConnection)
        }
    }

    /// How much longer than its own timeout a fetch may take before it is abandoned.
    static let stuckGrace: Duration = .seconds(1)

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
        typealias Fetched = Result<(body: Data, status: Int), any Error>
        // The fetch has its own timeout and knows whether it connected; this one only stops a stuck fetch.
        let fetched: Fetched? = await withTaskGroup(of: Fetched?.self) { group in
            group.addTask {
                do { return try await .success(fetch(url, timeout)) } catch { return .failure(error) }
            }
            group.addTask { try? await Task.sleep(for: timeout + Self.stuckGrace); return nil }
            let first = await group.next()
            group.cancelAll()
            return first.flatMap(\.self)
        }
        let latency = clock.now - start
        func fail(_ why: String, noConnection: Bool = false) -> SourceOutcome {
            SourceOutcome(
                url: url, country: nil, address: nil, latency: nil, failure: why, family: lane.family,
                noConnection: noConnection
            )
        }
        let reply: (body: Data, status: Int)
        switch fetched {
        case nil: return fail("timeout")
        case let .failure(error) where error is GeoNoConnection: return fail("no connection", noConnection: true)
        case .failure: return fail("timeout or network error")
        case let .success(value): reply = value
        }
        guard (200 ..< 300).contains(reply.status) else { return fail("HTTP status \(reply.status)") }
        let parsed = SourceParser.parse(reply.body, as: source.parser)
        guard parsed.country != nil else { return fail("unparseable response") }
        return SourceOutcome(
            url: url, country: parsed.country, address: parsed.address, latency: latency, failure: nil,
            family: lane.family
        )
    }
}
