import Foundation
import NetGuardCore
import Synchronization

/// Runs `GeoChecker` over the current sources. Debug builds can fake the country, which skips the network.
final class OverridableCountryChecker: CountryChecking {
    private struct State {
        var sources: [IPSource]
        var override: String?
    }

    private let geo: GeoChecker
    private let state: Mutex<State>

    init(geo: GeoChecker = GeoChecker(fetcher: NetGuardCore.URLSessionFetcher()), sources: [IPSource]) {
        self.geo = geo
        state = Mutex(State(sources: sources, override: nil))
    }

    func setSources(_ sources: [IPSource]) {
        state.withLock { $0.sources = sources }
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
        return await geo.check(current.sources)
    }
}
