import Foundation
import NetGuardCore
import Synchronization

/// Runs `GeoChecker` over the current sources. Without a system proxy, every IP family the network can
/// route is checked separately over fresh connections pinned to it, and both must agree; with a proxy the
/// check goes through it, like apps do. Debug builds can fake the country, which skips the network.
final class OverridableCountryChecker: CountryChecking {
    private struct State {
        var sources: [IPSource]
        var families: [IPFamily] = []
        var override: String?
    }

    private let state: Mutex<State>

    init(sources: [IPSource]) {
        state = Mutex(State(sources: sources, override: nil))
    }

    func setSources(_ sources: [IPSource]) {
        state.withLock { $0.sources = sources }
    }

    /// The families the current network path can route.
    func setFamilies(_ families: [IPFamily]) {
        state.withLock { $0.families = families }
    }

    #if DEBUG
        /// `nil` clears the override.
        func setOverride(_ country: String?) {
            state.withLock { $0.override = country?.uppercased() }
        }
    #endif

    func check() async -> CountryResult {
        let current = state.withLock { $0 }
        #if DEBUG
            if let override = current.override {
                return CountryResult(country: override, address: "203.0.113.7", outcomes: [])
            }
        #endif
        let lanes: [GeoLane] = if current.families.isEmpty || SystemProxyDetector.anyConfigured() {
            [GeoLane(family: nil) { try await NetGuardCore.URLSessionFetcher().get($0, timeout: $1) }]
        } else {
            current.families.map { family in
                let fetcher = FamilyFetcher(family: family)
                return GeoLane(family: family) { try await fetcher.get($0, timeout: $1) }
            }
        }
        return await GeoChecker(lanes: lanes).check(current.sources)
    }
}
