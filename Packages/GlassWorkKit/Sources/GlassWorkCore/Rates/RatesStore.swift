import Foundation
import Observation

/// What one service gave back in one refresh.
struct RateUpdate: Sendable {
    var quotes: [RateQuote]
    var cbrDays: [CBRDay]?
}

/// Talks to the three services. Knows nothing about schedules or the UI.
struct RateService: Sendable {
    let fetcher: any HTTPFetching

    func update(
        _ source: RateSource,
        pairs: [RatePair],
        known: RatesSnapshot,
        now: Date
    ) async throws -> RateUpdate {
        switch source {
        case .cbr: try await cbr(pairs, known: known.cbrDays)
        case .frankfurter: try await frankfurter(pairs, now: now)
        case .coinGecko: try await coinGecko(pairs, known: known)
        }
    }

    private func cbr(_ pairs: [RatePair], known: [CBRDay]) async throws -> RateUpdate {
        guard let url = CBR.latestURL else { throw URLError(.badURL) }
        var days = try await CBR.merged(CBR.day(from: fetcher.data(from: url)), into: known)
        // The charts are a bonus: a missing archive day never fails the refresh.
        while days.count < CBR.historyDays, let link = CBR.archiveURL(days.last?.previousURL),
              let data = try? await fetcher.data(from: link), let older = try? CBR.day(from: data),
              !days.contains(where: { $0.date == older.date })
        {
            days.append(older)
        }
        return RateUpdate(quotes: pairs.compactMap { CBR.quote(for: $0, days: days) }, cbrDays: days)
    }

    private func frankfurter(_ pairs: [RatePair], now: Date) async throws -> RateUpdate {
        var quotes: [RateQuote] = []
        for (base, group) in Dictionary(grouping: pairs, by: \.base) {
            guard let url = Frankfurter.seriesURL(base: base, quotes: group.map(\.quote), now: now) else { continue }
            try await quotes += Frankfurter.quotes(from: fetcher.data(from: url), pairs: group)
        }
        return RateUpdate(quotes: quotes)
    }

    private func coinGecko(_ pairs: [RatePair], known: RatesSnapshot) async throws -> RateUpdate {
        guard let url = CoinGecko.priceURL(pairs: pairs) else { throw URLError(.badURL) }
        var quotes = try await CoinGecko.quotes(from: fetcher.data(from: url), pairs: pairs)
        for index in quotes.indices {
            let pair = quotes[index].pair
            // The chart has a tighter limit than the price, so a refusal keeps the last chart.
            let fresh = await chart(for: pair)
            quotes[index].history = fresh ?? known.quote(for: pair)?.history ?? []
        }
        return RateUpdate(quotes: quotes)
    }

    private func chart(for pair: RatePair) async -> [RatePoint]? {
        guard let url = CoinGecko.chartURL(for: pair), let data = try? await fetcher.data(from: url) else { return nil }
        return try? CoinGecko.history(from: data)
    }
}

/// Exchange rates for the configured pairs. Asks only while something on screen needs them.
@MainActor
@Observable
public final class RatesStore {
    public private(set) var snapshot: RatesSnapshot
    public private(set) var status = FetchStatus.idle
    public private(set) var settings = RatesSettings()
    /// Services that did not answer last time, while others did.
    public private(set) var failedSources: Set<RateSource> = []
    /// Set by the app: true while the module is in the menu bar or a panel is open.
    public var isActive = false

    @ObservationIgnored private let service: RateService
    @ObservationIgnored private let store: SnapshotStore
    @ObservationIgnored private var schedules: [RateSource: RefreshSchedule]

    public init(fetcher: any HTTPFetching = URLSessionFetcher(), store: SnapshotStore = SnapshotStore()) {
        service = RateService(fetcher: fetcher)
        self.store = store
        let saved = store.read(RatesSnapshot.self, for: RatesSnapshot.key) ?? RatesSnapshot()
        snapshot = saved
        // Compact legacy duplicates on disk even when the next network refresh fails.
        if saved.updatedAt != nil {
            try? store.write(saved, for: RatesSnapshot.key)
        }
        schedules = Dictionary(uniqueKeysWithValues: RateSource.allCases.map {
            ($0, RefreshSchedule(lastSuccess: saved.updatedAt, every: Self.interval(of: $0)))
        })
    }

    /// No service could be reached, so everything on screen is the last known data.
    public var isStale: Bool {
        status == .offline
    }

    public func isUnavailable(_ pair: RatePair) -> Bool {
        !isStale && pair.source.map(failedSources.contains) == true
    }

    public var shownQuote: RateQuote? {
        settings.shownPair.flatMap(snapshot.quote(for:))
    }

    public func apply(_ new: RatesSettings) {
        guard new != settings else { return }
        let pairsChanged = new.pairs != settings.pairs
        settings = new
        if pairsChanged {
            snapshot.quotes.removeAll { !new.pairs.contains($0.pair) }
            expireAll()
        }
    }

    /// Owner's table (2026-11-16): the central bank sets its rates once a day, crypto moves all the time.
    nonisolated static func interval(of source: RateSource) -> TimeInterval {
        switch source {
        case .cbr: 60 * 60
        case .coinGecko: 15 * 60
        case .frankfurter: RefreshSchedule.interval
        }
    }

    /// Sources with pairs on screen whose turn has come.
    func dueSources(at date: Date) -> Set<RateSource> {
        Set(settings.pairs.compactMap(\.source).filter { schedules[$0]?.isDue(at: date) ?? true })
    }

    private func expireAll() {
        for source in schedules.keys {
            schedules[source]?.expire()
        }
    }

    /// Called on every monitor read, which also pauses this during sleep.
    public func tick(at date: Date) {
        guard isActive, status != .loading, !settings.pairs.isEmpty else { return }
        let due = dueSources(at: date)
        guard !due.isEmpty else { return }
        Task { await refresh(at: date, only: due) }
    }

    /// Clears the wait after a failure, for the Retry button.
    public func retry() async {
        expireAll()
        await refresh()
    }

    /// Asks every service in parallel. One that fails leaves the others' results in place.
    public func refresh(at date: Date = Date(), only sources: Set<RateSource>? = nil) async {
        guard status != .loading else { return }
        status = .loading
        let pairs = settings.pairs.filter { pair in
            pair.source.map { sources?.contains($0) ?? true } ?? false
        }
        let groups = Dictionary(grouping: pairs) { $0.source ?? .cbr }
        let outcomes = await fetch(groups, at: date)
        apply(outcomes, pairs: settings.pairs, at: date)
    }

    private func fetch(
        _ groups: [RateSource: [RatePair]],
        at date: Date
    ) async -> [RateSource: Result<RateUpdate, any Error>] {
        let service = service
        let known = snapshot
        return await withTaskGroup(of: (RateSource, Result<RateUpdate, any Error>).self) { group in
            for (source, pairs) in groups {
                group.addTask {
                    do {
                        return try await (
                            source,
                            .success(service.update(source, pairs: pairs, known: known, now: date))
                        )
                    } catch {
                        return (source, .failure(error))
                    }
                }
            }
            var outcomes: [RateSource: Result<RateUpdate, any Error>] = [:]
            for await (source, outcome) in group {
                outcomes[source] = outcome
            }
            return outcomes
        }
    }

    func apply(_ outcomes: [RateSource: Result<RateUpdate, any Error>], pairs: [RatePair], at date: Date) {
        // Pair identity bounds the merge even when a saved snapshot or a service repeats a quote.
        var byPair = Dictionary(snapshot.quotes.map { ($0.pair, $0) }, uniquingKeysWith: { first, _ in first })
        var order = snapshot.quotes.map(\.pair)
        var days = snapshot.cbrDays
        var failed: [RateSource: any Error] = [:]
        for (source, outcome) in outcomes {
            switch outcome {
            case let .success(update):
                byPair = byPair.filter { $0.value.source != source }
                order.removeAll { byPair[$0] == nil }
                var incoming: Set<RatePair> = []
                for quote in update.quotes where incoming.insert(quote.pair).inserted {
                    if byPair[quote.pair] == nil {
                        order.append(quote.pair)
                    }
                    byPair[quote.pair] = quote
                }
                days = update.cbrDays ?? days
            case let .failure(error):
                failed[source] = error
            }
        }
        let anySucceeded = failed.count < outcomes.count
        if anySucceeded {
            let new = RatesSnapshot(
                quotes: order.filter { pairs.contains($0) }.compactMap { byPair[$0] },
                cbrDays: days, updatedAt: date
            )
            snapshot = new
            try? store.write(new, for: RatesSnapshot.key)
        }
        failedSources = failedSources.subtracting(outcomes.keys).union(failed.keys)
        for source in outcomes.keys {
            schedules[source]?.record(success: failed[source] == nil, at: date)
        }
        status = Self.status(failed: failed.values.map(\.self), anySucceeded: anySucceeded)
    }

    private static func status(failed: [any Error], anySucceeded: Bool) -> FetchStatus {
        if failed.isEmpty {
            return .ready
        }
        return !anySucceeded && failed.allSatisfy(FetchStatus.isOffline) ? .offline : .failed
    }
}
