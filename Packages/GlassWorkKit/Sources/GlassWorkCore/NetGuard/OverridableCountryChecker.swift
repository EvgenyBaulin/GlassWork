import Foundation
import NetGuardCore
import Synchronization

/// Runs `GeoChecker` over the current sources. Every IP family the network can route is checked over a
/// fresh direct connection pinned to it. With a system proxy, the check through the proxy is one more lane:
/// all answers must agree, so a proxy cannot hide direct traffic that leaves from another country. Debug
/// builds can fake the country, which skips the network.
final class OverridableCountryChecker: CountryChecking {
    /// How long a check waits for the first path update before it gives up with "unknown".
    static let pathWait: Duration = .seconds(3)

    private struct State {
        var sources: [IPSource]
        /// nil until the first path update: a check must not run without knowing the families.
        var families: [IPFamily]?
        var proxyOnlyNetwork = false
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

    func setProxyOnlyNetwork(_ enabled: Bool) {
        state.withLock { $0.proxyOnlyNetwork = enabled }
    }

    #if DEBUG
        /// `nil` clears the override.
        func setOverride(_ country: String?) {
            state.withLock { $0.override = country?.uppercased() }
        }
    #endif

    func check() async -> CountryResult {
        #if DEBUG
            if let override = state.withLock({ $0.override }) {
                return CountryResult(country: override, address: "203.0.113.7", outcomes: [])
            }
        #endif
        let current = await currentState()
        let lanes = Self.lanes(
            families: current.families ?? [],
            proxy: SystemProxyDetector.anyConfigured(),
            proxyOnlyNetwork: current.proxyOnlyNetwork
        )
        guard !lanes.isEmpty else { return CountryResult(country: nil, address: nil, outcomes: []) }
        return await GeoChecker(lanes: lanes).check(current.sources)
    }

    /// Direct lanes for every routable family; plus the proxy lane when a proxy is set. Direct lanes are
    /// optional only on a declared proxy-only network.
    static func lanes(families: [IPFamily], proxy: Bool, proxyOnlyNetwork: Bool) -> [GeoLane] {
        var lanes = families.map { family in
            let fetcher = FamilyFetcher(family: family)
            return GeoLane(family: family, required: !(proxy && proxyOnlyNetwork)) {
                try await fetcher.get($0, timeout: $1)
            }
        }
        if proxy {
            lanes.append(GeoLane(family: nil) { try await NetGuardCore.URLSessionFetcher().get($0, timeout: $1) })
        }
        return lanes
    }

    /// The state once the families are known (or after `pathWait`).
    private func currentState() async -> State {
        let clock = ContinuousClock()
        let deadline = clock.now + Self.pathWait
        while true {
            let current = state.withLock { $0 }
            if current.families != nil || clock.now >= deadline || Task.isCancelled {
                return current
            }
            try? await Task.sleep(for: .milliseconds(50))
        }
    }
}
