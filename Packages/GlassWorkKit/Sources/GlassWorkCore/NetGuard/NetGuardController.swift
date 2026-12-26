import AppKit
import Foundation
import NetGuardCore
import Observation
import os

/// Network protection: checks the country of the public IP and tells the network filter extension what
/// to block. Glues `GuardCoordinator` to the system: network path, local proxy, wake, the filter (XPC),
/// its installation and the settings file.
///
/// Exists only in builds signed for it (`GWNetGuard` = YES and a team in Info.plist); see `make`.
@MainActor @Observable
public final class NetGuardController {
    /// Info.plist key set from the `GW_NETGUARD` build setting.
    public static let infoKey = "GWNetGuard"

    /// How long the filter link may stay down (counted from when the filter is known to be installed,
    /// so also right after launch) before the UI says so.
    static let linkGrace: Duration = .seconds(15)
    /// Shortest time between retries of failed list downloads that follow a good country check.
    static let listRetryGap: TimeInterval = 300

    public let store: NetGuardSettingsStore
    public let coordinator: GuardCoordinator
    /// Downloaded `geosite:` lists; their expansion reaches the filter through the coordinator.
    public let siteLists: SiteListStore
    let link: FilterLink
    let installer: ExtensionInstaller
    let checker: OverridableCountryChecker

    public var settings: GuardSettings {
        var value = store.settings
        if isProtectionPaused { value.protectionEnabled = false }
        return value
    }

    public typealias SessionState = GlassWorkCore.SessionState.NetGuard
    public internal(set) var isProtectionPaused = false
    public internal(set) var pauseEnds: Date?
    /// The running extension confirmed that it ends a pause by itself; pausing is offered only then.
    public internal(set) var filterSupportsPause = false
    @ObservationIgnored public var onSessionChange: (() -> Void)?
    @ObservationIgnored var pauseTask: Task<Void, Never>?
    /// Watches for a changed system clock while a pause runs.
    @ObservationIgnored var clockTask: Task<Void, Never>?
    /// Wall-clock time; tests move it.
    @ObservationIgnored var now: () -> Date = Date.init
    /// A saved pause waiting for a fresh report of the extension's actual pause state.
    @ObservationIgnored var pendingPause: Date?
    @ObservationIgnored var pauseRestoreTask: Task<Void, Never>?

    /// True once the filter link has been disconnected for longer than `linkGrace`.
    public private(set) var linkStale = false

    @ObservationIgnored private let log = Logger(subsystem: "io.github.evgenybaulin.GlassWork", category: "netguard")
    @ObservationIgnored private let pathWatcher = PathWatcher()
    @ObservationIgnored private var started = false
    @ObservationIgnored private var lastListRetry = Date.distantPast
    /// Default route at the last good check; the tunnel rule compares against it.
    @ObservationIgnored private var tunnelBaseline: DefaultRoute?
    @ObservationIgnored private var currentRoute: DefaultRoute?
    @ObservationIgnored private var currentGateways: [String] = []
    @ObservationIgnored private var currentFamilies: [IPFamily]?
    @ObservationIgnored private var proxyTask: Task<Void, Never>?
    @ObservationIgnored private var proxyEndpoint: ProxyEndpoint?
    @ObservationIgnored private var proxyReportedDown = false
    public private(set) var proxyAlternative: ProxyEndpoint?
    @ObservationIgnored private var proxyHintTask: Task<Void, Never>?
    @ObservationIgnored private let proxyDetector: LocalProxyDetector
    @ObservationIgnored private var wakeTask: Task<Void, Never>?
    @ObservationIgnored private var sleepTask: Task<Void, Never>?
    @ObservationIgnored private var linkHealthTask: Task<Void, Never>?
    @ObservationIgnored private var linkStaleTask: Task<Void, Never>?
    /// An activation request for an outdated extension is sent at most once per launch.
    @ObservationIgnored private var activationRequested = false

    /// The controller of this build, or nil when the build cannot run the network filter.
    public static func makeIfAvailable(bundle: Bundle = .main) -> NetGuardController? {
        guard (bundle.object(forInfoDictionaryKey: infoKey) as? String)?.uppercased() == "YES",
              let names = XPCNames.current
        else { return nil }
        return NetGuardController(names: names)
    }

    init(
        names: XPCNames,
        store: NetGuardSettingsStore = NetGuardSettingsStore(),
        siteLists: SiteListStore = SiteListStore(),
        proxyDetector: LocalProxyDetector = LocalProxyDetector()
    ) {
        self.store = store
        self.siteLists = siteLists
        self.proxyDetector = proxyDetector
        let checker = OverridableCountryChecker(sources: store.settings.sources)
        checker.setProxyOnlyNetwork(store.settings.proxyOnlyNetwork)
        self.checker = checker
        let link = FilterLink(names: names)
        self.link = link
        coordinator = GuardCoordinator(
            settings: store.settings,
            checker: checker,
            sink: link,
            clock: ContinuousClock()
        )
        installer = ExtensionInstaller(filterIdentifier: names.filterIdentifier)
    }

    /// Starts at app launch, not when a panel opens: protection must run without any UI.
    public func start() {
        guard !started else { return }
        started = true

        coordinator.onCheckApplied = { [weak self] mark in
            guard let self, mark.good else { return }
            tunnelBaseline = currentRoute
            // Traffic that was paused may have kept a list download from finishing: try again, at most
            // every few minutes so a list that does not exist is not asked for after every check.
            let pending = !siteLists.failedNames.isEmpty || !siteLists.missingReferences(in: settings.rulesText).isEmpty
            if pending, Date().timeIntervalSince(lastListRetry) > Self.listRetryGap {
                lastListRetry = Date()
                refreshLists()
            }
        }
        startSiteLists()
        link.checkNowHandler = { [weak self] in
            await self?.coordinator.checkNow() ?? false
        }
        link.onPing = { [weak self] reply, elapsed in self?.pingReceived(reply, elapsed: elapsed) }
        coordinator.setDNSResolvers(SystemDNSResolvers.current())
        #if DEBUG
            // `-NetGuardCountryOverride RU` on the command line fakes the country from the first check on.
            if let code = UserDefaults.standard.string(forKey: "NetGuardCountryOverride"), !code.isEmpty {
                checker.setOverride(code)
            }
        #endif
        // `.started` reaches the state machine before any snapshot is published.
        coordinator.handle(.started)
        link.start()

        pathWatcher.onChange = { [weak self] route, gateways, families in
            self?.pathChanged(route, gateways: gateways, families: families)
        }
        pathWatcher.start()
        reconfigureProxyWatch()
        observeWake()
        observeLinkHealth()
        installer.observeChanges()
        Task { await installer.refreshStatus() }
        log.info("netguard: started")
    }

    /// The single entry point for settings changes from the UI.
    public func updateSettings(replacingDamaged: Bool = false, _ edit: (inout GuardSettings) -> Void) {
        let old = store.settings
        let new = store.update(replacingDamaged: replacingDamaged, edit)
        guard new != old else { return }
        checker.setSources(new.sources)
        checker.setProxyOnlyNetwork(new.proxyOnlyNetwork)
        coordinator.updateSettings(
            engineSettings, listRules: siteLists.expansions(forRules: new.rulesText),
            problems: siteLists.expansionProblems(forRules: new.rulesText),
            incomplete: siteLists.incompleteExpansion(forRules: new.rulesText)
        )
        if !new.tunnelWatch {
            tunnelBaseline = nil
        }
        reconfigureProxyWatch()
        siteLists.setInterval(minutes: new.listRefreshMinutes)
        if new.rulesText != old.rulesText, !siteLists.missingReferences(in: new.rulesText).isEmpty {
            refreshLists(onlyMissing: true)
        }
    }

    /// True when this was the first country, which turned protection on.
    @discardableResult
    public func addCountry(_ code: String) -> Bool {
        let first = store.settings.allowedCountries.isEmpty
        updateSettings { $0.addCountry(code) }
        return first && store.settings.switchIsOn
    }

    /// Removing the last country switches protection off, so a running pause ends with it.
    public func removeCountry(_ code: String) {
        updateSettings { $0.allowedCountries.removeAll { $0 == code } }
        if store.settings.allowedCountries.isEmpty {
            pauseProtection(until: nil)
        }
    }

    /// Adds one rule line below the current ones.
    public func addRule(_ line: String) {
        updateSettings { settings in
            let current = settings.rulesText.trimmingCharacters(in: .whitespacesAndNewlines)
            settings.rulesText = current.isEmpty ? line : current + "\n" + line
        }
    }

    // MARK: Site lists

    private func publishLists(for rules: String) {
        coordinator.setListRules(
            siteLists.expansions(forRules: rules),
            problems: siteLists.expansionProblems(forRules: rules),
            incomplete: siteLists.incompleteExpansion(forRules: rules)
        )
    }

    private func startSiteLists() {
        siteLists.onChange = { [weak self] in
            guard let self else { return }
            publishLists(for: settings.rulesText)
        }
        publishLists(for: settings.rulesText)
        siteLists.startSchedule(minutes: settings.listRefreshMinutes) { [weak self] in
            self.map { RuleSet.listReferences(in: $0.settings.rulesText) } ?? []
        }
        refreshLists()
    }

    /// Downloads the lists the rules refer to; also the "Update Now" button.
    public func refreshLists(onlyMissing: Bool = false, includeCatalog: Bool = true) {
        let references = RuleSet.listReferences(in: settings.rulesText)
        Task { [siteLists] in
            await siteLists.refresh(references, onlyMissing: onlyMissing)
            if includeCatalog {
                await siteLists.refreshCatalogIfOld()
            }
        }
    }

    /// "Update Now": asks again for every list and for the list of names.
    public func updateListsNow() {
        let references = RuleSet.listReferences(in: settings.rulesText)
        Task { [siteLists] in
            await siteLists.refresh(references)
            await siteLists.refreshCatalog()
        }
    }

    public func checkNow() async {
        await coordinator.checkNow()
    }

    /// At quit: the filter applies the app-absent policy at once instead of after the heartbeat timeout.
    public func prepareToQuit() {
        link.leave()
        link.stop()
    }

    /// Flows the filter could not name in block-listed mode (they cannot match a rule).
    public var undeterminedNames: Int {
        link.undeterminedNames
    }

    /// Some rule lines cannot be used.
    public var rulesHaveProblems: Bool {
        coordinator.lastSnapshot?.rulesHaveProblems ?? false
    }

    /// The running extension is not the bundled one (it may not read this app's snapshots): ask the
    /// system to activate the bundled one, which replaces it.
    func pingReceived(_ reply: String, elapsed: TimeInterval = 0) {
        pauseSupportReported(reply, elapsed: elapsed)
        guard !activationRequested,
              FilterVersion.needsActivation(pingReply: reply, appVersion: FilterVersion.of(.main))
        else { return }
        activationRequested = true
        log.info("netguard: running filter is outdated, activating the bundled one")
        installer.install()
    }

    /// Offers an endpoint; only an explicit settings edit starts watching it.
    public func detectLocalProxy() async -> ProxyEndpoint? {
        await proxyDetector.detect()
    }

    public func useProxyAlternative() {
        guard let endpoint = proxyAlternative else { return }
        updateSettings { $0.proxyWatch = endpoint }
    }

    // MARK: Filter health

    /// Why the filter does not protect traffic, or nil when it does (installed, and the link is up or has
    /// been down for less than `linkGrace`).
    public var filterIssue: NetGuardFilterIssue? {
        switch installer.status {
        case .unknown: nil
        case .notInstalled: .notInstalled
        case .awaitingApproval: .awaitingApproval
        case .failed: .failed
        case .installed:
            if !installer.filterEnabled {
                .filterOff
            } else {
                linkStale ? .notResponding : nil
            }
        }
    }

    public var display: NetGuardDisplay {
        NetGuardDisplay(state: coordinator.state, filterIssue: filterIssue)
    }

    /// The error text of a failed installation, for the panel.
    public var installError: String? {
        if case let .failed(message) = installer.status {
            message
        } else {
            nil
        }
    }

    /// "Fix": approval happens in System Settings; otherwise the activation request is sent again.
    public func fixFilter() {
        if installer.status == .awaitingApproval,
           let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension")
        {
            NSWorkspace.shared.open(url)
        } else if filterIssue == .filterOff {
            Task { await installer.enableFilter() }
        } else {
            installer.install()
        }
    }

    private struct LinkHealth: Equatable {
        var installed: Bool
        var connected: Bool
    }

    private func observeLinkHealth() {
        let link = link
        let installer = installer
        linkHealthTask = Task { [weak self] in
            let health = Observations {
                LinkHealth(installed: installer.status == .installed, connected: link.status == .connected)
            }
            for await value in health {
                guard let self else { return }
                linkHealthChanged(value)
            }
        }
    }

    /// The grace starts when the filter is known to be installed and the link is down; it is reset
    /// whenever the filter is not (known to be) installed or the link comes up.
    private func linkHealthChanged(_ health: LinkHealth) {
        guard health.installed, !health.connected else {
            linkStaleTask?.cancel()
            linkStaleTask = nil
            if linkStale {
                linkStale = false
            }
            return
        }
        // Already counting (or already stale): a repeated value does not restart the grace.
        guard linkStaleTask == nil, !linkStale else { return }
        linkStaleTask = Task { [weak self] in
            try? await Task.sleep(for: Self.linkGrace)
            guard !Task.isCancelled, let self else { return }
            linkStaleTask = nil
            if installer.status == .installed, link.status == .disconnected {
                linkStale = true
            }
        }
    }

    // MARK: Network path

    /// A change of the routable IP families alone (IPv6 appearing on the same Wi-Fi) is a network change:
    /// a check that ran without that family must not count.
    private func pathChanged(_ route: DefaultRoute, gateways: [String], families: [IPFamily]) {
        let previous = currentFamilies
        currentFamilies = families
        checker.setFamilies(families)
        coordinator.setDNSResolvers(SystemDNSResolvers.current())
        if let previous, previous != families, currentRoute == route, currentGateways == gateways {
            coordinator.handle(.networkChanged)
        }
        routeChanged(route, gateways: gateways)
    }

    private func routeChanged(_ route: DefaultRoute, gateways: [String]) {
        let previous = currentRoute
        let previousGateways = currentGateways
        currentRoute = route
        currentGateways = gateways
        // NWPathMonitor also fires for unrelated path attributes; an identical route is not a change
        // (and a repeated `.tunnelLost` would keep resetting the unblock counters). Another network on
        // the same interface keeps the route but brings other gateways: check again right away.
        guard previous != route else {
            if previous != nil, gateways != previousGateways, !gateways.isEmpty {
                coordinator.handle(.networkChanged)
            }
            return
        }
        if store.settings.tunnelWatch, TunnelRule.isLost(baseline: tunnelBaseline, current: route) {
            log.info("netguard: tunnel lost")
            coordinator.handle(.tunnelLost)
        }
        // The first update only establishes the route; `.started` already asked for a check. If a good
        // check finished before it arrived, its baseline was nil: seed it with this route.
        guard previous != nil else {
            if tunnelBaseline == nil, coordinator.state == .allowed,
               coordinator.lastSnapshot?.lastGoodCheckAt != nil
            {
                tunnelBaseline = route
            }
            return
        }
        coordinator.handle(.networkChanged)
    }

    // MARK: Local proxy

    func reconfigureProxyWatch() {
        let current = store.settings
        let wanted = current.protectionEnabled && !isProtectionPaused ? current.proxyWatch : nil
        guard wanted != proxyEndpoint || (wanted != nil && proxyTask == nil) else { return }
        proxyTask?.cancel()
        proxyTask = nil
        clearProxyHint()
        proxyEndpoint = wanted
        if proxyReportedDown {
            // The watched endpoint is gone or changed: the old "down" no longer applies.
            proxyReportedDown = false
            coordinator.handle(.proxyRecovered)
        }
        guard let endpoint = wanted else { return }
        let watcher = ProxyWatcher(endpoint: endpoint)
        proxyTask = Task { [weak self] in
            for await event in await watcher.events() {
                guard !Task.isCancelled, let self else { return }
                proxyEvent(event)
            }
        }
    }

    private func proxyEvent(_ event: ProxyEvent) {
        switch event {
        case .down:
            log.info("netguard: proxy down")
            proxyReportedDown = true
            coordinator.handle(.proxyDown)
            lookForProxyAlternative()
        case .recovered:
            log.info("netguard: proxy recovered")
            proxyReportedDown = false
            clearProxyHint()
            coordinator.handle(.proxyRecovered)
        }
    }

    private func clearProxyHint() {
        proxyHintTask?.cancel()
        proxyHintTask = nil
        proxyAlternative = nil
    }

    /// Keep looking while the watched proxy is down, including when a client starts on a new port later.
    /// This only updates the suggestion: the coordinator keeps the original proxy-down pause.
    private func lookForProxyAlternative() {
        clearProxyHint()
        guard let watched = proxyEndpoint else { return }
        proxyHintTask = Task { [weak self, proxyDetector] in
            while !Task.isCancelled {
                let detected = await proxyDetector.detect(excluding: watched)
                guard !Task.isCancelled, let self,
                      proxyEndpoint == watched, proxyReportedDown else { return }
                proxyAlternative = LocalProxyDetector.alternative(
                    watched: watched, isDown: proxyReportedDown, detected: detected
                )
                try? await Task.sleep(for: .seconds(10), tolerance: .seconds(2))
            }
        }
    }

    // MARK: Wake

    private func observeWake() {
        wakeTask = Task { [weak self] in
            let wakes = NSWorkspace.shared.notificationCenter.notifications(named: NSWorkspace.didWakeNotification)
            for await _ in wakes {
                guard let self else { return }
                expirePauseIfOver()
                log.info("netguard: did wake")
                coordinator.handle(.didWake)
                siteLists.resume()
                refreshLists()
            }
        }
        sleepTask = Task { [weak self] in
            let sleeps = NSWorkspace.shared.notificationCenter.notifications(named: NSWorkspace.willSleepNotification)
            for await _ in sleeps {
                self?.siteLists.pause()
            }
        }
    }
}
