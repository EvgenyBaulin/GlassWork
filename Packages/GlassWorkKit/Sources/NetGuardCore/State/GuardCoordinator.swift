import Foundation
import Observation

/// Determines the current country. The app passes a `GeoChecker` wrapper (or a debug override).
public protocol CountryChecking: Sendable {
    func check() async -> CountryResult
}

/// Receives every new snapshot, in revision order.
public protocol SnapshotSink: Sendable {
    func send(_ snapshot: GuardSnapshot) async
}

public struct CheckMark: Equatable, Sendable {
    public let checkedAt: Date
    public let good: Bool

    public init(checkedAt: Date, good: Bool) {
        self.checkedAt = checkedAt
        self.good = good
    }
}

/// Runs `GuardStateMachine`: executes its effects (checks, timers) and publishes snapshots.
///
/// - At most one country check runs at a time; plain `checkNow()` calls join it.
/// - Events that invalidate the network context (`started`, `networkChanged`, `didWake`, `tunnelLost`,
///   `proxyDown`) bump the check generation and cancel the in-flight check; a result from an older
///   generation is discarded, never fed to the machine.
/// - No snapshot is published before `.started`. After that, every change of the snapshot content
///   (state, settings, last good check) is sent with the next revision, starting at 1.
@MainActor @Observable
public final class GuardCoordinator {
    public static let historyLimit = 30

    public private(set) var state: GuardState
    public private(set) var settings: GuardSettings
    public private(set) var lastResult: CountryResult?
    public private(set) var history: [CheckMark] = []
    public private(set) var lastCheckAt: Date?
    public private(set) var blockedSince: Date?
    /// The last snapshot handed to the sink.
    public private(set) var lastSnapshot: GuardSnapshot?

    /// Called after a check result was applied (not for discarded stale results).
    @ObservationIgnored public var onCheckApplied: ((CheckMark) -> Void)?

    /// Number of stale results thrown away (for tests and diagnostics).
    @ObservationIgnored public private(set) var discardedResults = 0

    @ObservationIgnored private var machine: GuardStateMachine
    @ObservationIgnored private let checker: any CountryChecking
    @ObservationIgnored private let sink: any SnapshotSink
    @ObservationIgnored private let clock: any Clock<Duration>
    @ObservationIgnored private let now: @Sendable () -> Date

    /// Expanded rule lines of each `geosite:` reference, by `SiteListReference.key`.
    @ObservationIgnored private var listRules: [String: [String]] = [:]
    /// The lists are incomplete, or some of their lines cannot be used by the filter.
    @ObservationIgnored private var listProblems = false
    @ObservationIgnored private var listIncomplete = false

    @ObservationIgnored private var started = false
    /// The system's DNS resolvers, sent with every snapshot (DNS to them is exempt in the filter).
    @ObservationIgnored private var dnsResolvers: [String] = []
    @ObservationIgnored private var revision = 0
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var inFlight: (generation: Int, task: Task<Bool, Never>)?
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var sendChain: Task<Void, Never>?

    public init(
        settings: GuardSettings,
        checker: any CountryChecking,
        sink: any SnapshotSink,
        clock: any Clock<Duration>,
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        machine = GuardStateMachine(settings: settings)
        state = machine.state
        self.settings = settings
        self.checker = checker
        self.sink = sink
        self.clock = clock
        self.now = now
    }

    // MARK: Public API

    public func handle(_ event: GuardEvent) {
        if !started {
            switch event {
            case .started:
                started = true
            case let .settingsChanged(new):
                // Before start the machine stays off; it just adopts the settings.
                machine = GuardStateMachine(settings: new)
                syncObserved()
                refreshListIssues()
                return
            default:
                return
            }
        }
        switch event {
        case .started, .networkChanged, .didWake, .tunnelLost, .proxyDown:
            invalidateInFlightCheck()
        case let .settingsChanged(new):
            let turnsOff = !GuardStateMachine.isEnabled(new)
            if turnsOff || new.sources != machine.settings.sources {
                invalidateInFlightCheck()
            }
            if turnsOff {
                cancelTimer()
            }
        case .checkCompleted, .proxyRecovered:
            break
        }
        apply(event)
        ensureProgress()
    }

    /// Hands over the expansion of `geosite:` lines. A line without an entry here contributes nothing.
    /// `problems` says a referenced list is missing, failed or cut short. Lines the filter cannot use (an
    /// invalid or unsafe `regexp:` from upstream) are listed in `listIssues`, recomputed only on a change.
    /// Either one is reported through the snapshot's "rules have problems" flag.
    /// `incomplete` says some of the named domains are unknown: see `holdsAllForMissingList`.
    /// Publishes a snapshot when the rules the filter gets change.
    public func setListRules(_ rules: [String: [String]], problems: Bool = false, incomplete: Bool = false) {
        guard rules != listRules || problems != listProblems || incomplete != listIncomplete else { return }
        if rules != listRules {
            listRulesVersion += 1
        }
        listRules = rules
        listProblems = problems
        listIncomplete = incomplete
        publishIfChanged()
    }

    /// Settings and their list expansions form one policy; publish only after both are installed.
    public func updateSettings(
        _ settings: GuardSettings, listRules rules: [String: [String]],
        problems: Bool = false, incomplete: Bool = false
    ) {
        if rules != listRules { listRulesVersion += 1 }
        listRules = rules
        listProblems = problems
        listIncomplete = incomplete
        handle(.settingsChanged(settings))
    }

    /// In block-listed mode a list that is not (fully) there hides which sites have to be paused, so the
    /// filter gets no exceptions at all: while traffic is paused, everything not exempt is.
    public private(set) var holdsAllForMissingList = false

    private func listUnknown(_ settings: GuardSettings) -> Bool {
        guard settings.mode == .blockListed, !settings.unreadable else { return false }
        return listIncomplete
            || RuleSet.listReferences(in: settings.rulesText).contains { listRules[$0.key] == nil }
    }

    /// Lines of the referenced site lists that the filter cannot use (shown in Settings).
    public private(set) var listIssues: [ListRuleIssue] = []
    @ObservationIgnored private var listRulesVersion = 0
    /// What `listIssues` was computed for: the rules text and the list version.
    @ObservationIgnored private var listIssuesKey: (text: String, version: Int)?

    private var unusableListLines: Bool {
        !listIssues.isEmpty
    }

    /// Recomputed only when the rules text or the lists change (parsing large lists is not free).
    private func refreshListIssues() {
        let text = machine.settings.rulesText
        if let key = listIssuesKey, key.text == text, key.version == listRulesVersion {
            return
        }
        listIssuesKey = (text, listRulesVersion)
        let lines = text.split(whereSeparator: \.isNewline).map(String.init)
        let issues = RuleExpansion.listIssues(lines, lists: listRules)
        if issues != listIssues {
            listIssues = issues
        }
    }

    /// Runs a check, or joins the one in flight. Returns true once a result was applied to the machine.
    /// If the joined check is superseded by a newer generation, waits for the newer check instead.
    @discardableResult
    public func checkNow() async -> Bool {
        while true {
            guard started, machine.state != .off else { return false }
            let flight = startOrJoinCheck()
            if await flight.task.value {
                return true
            }
            // Not superseded: the result simply was not applied (e.g. protection turned off).
            if flight.generation == generation {
                return false
            }
        }
    }

    /// Waits until every snapshot handed out so far has been delivered to the sink.
    /// While the machine is enabled there is always an in-flight check or an armed timer.
    /// Checked after every event in debug builds; exposed for tests.
    var progressInvariantHolds: Bool {
        machine.state == .off || inFlight != nil || timer != nil
    }

    /// Called when the system's resolvers change; publishes a snapshot when they did.
    public func setDNSResolvers(_ resolvers: [String]) {
        guard resolvers != dnsResolvers else { return }
        dnsResolvers = resolvers
        publishIfChanged()
    }

    public func settle() async {
        await sendChain?.value
    }

    // MARK: Checks

    private func invalidateInFlightCheck() {
        generation += 1
        inFlight?.task.cancel()
        inFlight = nil
    }

    private func startOrJoinCheck() -> (generation: Int, task: Task<Bool, Never>) {
        if let inFlight {
            return inFlight
        }
        cancelTimer()
        let gen = generation
        let checker = checker
        // A good result counts from when the check started: the filter compares it with the time of the
        // last network change, and a check that began on the old network must not look newer.
        let startedAt = now()
        let task = Task { [weak self] () -> Bool in
            // Superseded before it started: do not hit the network at all.
            guard !Task.isCancelled else { return false }
            let result = await checker.check()
            guard let self else { return false }
            return complete(result, generation: gen, startedAt: startedAt)
        }
        let flight = (generation: gen, task: task)
        inFlight = flight
        return flight
    }

    private func complete(_ result: CountryResult, generation gen: Int, startedAt: Date) -> Bool {
        if inFlight?.generation == gen {
            inFlight = nil
        }
        guard gen == generation, started, machine.state != .off else {
            discardedResults += 1
            return false
        }
        let checkedAt = now()
        // Without consensus (sources or lanes disagree, too few answers, a family without answers) the
        // country is unknown, and "pause when unknown" decides. The panel names the disagreeing answers.
        let country = result.country
        let mark = CheckMark(checkedAt: checkedAt, good: isAllowed(country))
        lastResult = result
        lastCheckAt = checkedAt
        history.append(mark)
        if history.count > Self.historyLimit {
            history.removeFirst(history.count - Self.historyLimit)
        }
        apply(.checkCompleted(country: country), at: startedAt)
        ensureProgress()
        onCheckApplied?(mark)
        return true
    }

    private func isAllowed(_ country: String?) -> Bool {
        guard let countryCode = country?.trimmingCharacters(in: .whitespaces).uppercased() else { return false }
        return machine.settings.allowedCountries.contains {
            $0.trimmingCharacters(in: .whitespaces).uppercased() == countryCode
        }
    }

    // MARK: Machine and effects

    private func apply(_ event: GuardEvent, at time: Date? = nil) {
        let effects = machine.handle(event, now: time ?? now())
        syncObserved()
        publishIfChanged()
        for effect in effects {
            switch effect {
            case .checkNow:
                _ = startOrJoinCheck()
            case let .scheduleCheck(delay):
                schedule(after: delay)
            }
        }
    }

    /// Some events invalidate the in-flight check without the machine asking for a new one (e.g. a
    /// sources-only settings change). Without a follow-up, nothing would run until the next network
    /// or wake event, and strict mode would stay blocked in `.checking`.
    private func ensureProgress() {
        if machine.state != .off, inFlight == nil, timer == nil {
            _ = startOrJoinCheck()
        }
        assert(progressInvariantHolds, "enabled machine with neither a check in flight nor a timer")
    }

    private func schedule(after delay: Duration) {
        cancelTimer()
        let clock = clock
        timer = Task { [weak self] in
            do { try await clock.sleep(for: delay) } catch { return }
            guard !Task.isCancelled, let self else { return }
            await checkNow()
        }
    }

    private func cancelTimer() {
        timer?.cancel()
        timer = nil
    }

    private func syncObserved() {
        let newState = machine.state
        if case .blocked = newState {
            if blockedSince == nil {
                blockedSince = now()
            }
        } else if blockedSince != nil {
            blockedSince = nil
        }
        if state != newState {
            state = newState
        }
        if settings != machine.settings {
            settings = machine.settings
        }
    }

    // MARK: Snapshots

    /// Hosts of the enabled sources, lowercased, without duplicates, in source order.
    private var exemptHosts: [String] {
        var seen = Set<String>()
        return machine.settings.sources.filter(\.enabled).compactMap { $0.url.host()?.lowercased() }
            .filter { seen.insert($0).inserted }
    }

    /// Replaces each `geosite:` line by its expansion (see `RuleExpansion`); lists with nothing downloaded
    /// yet add nothing.
    private func expandedRules(_ lines: [String]) -> [String] {
        guard lines.contains(where: RuleSet.isListLine) else { return lines }
        return RuleExpansion.expand(lines, lists: listRules).rules
    }

    private func publishIfChanged() {
        refreshListIssues()
        let unknown = listUnknown(machine.settings)
        if holdsAllForMissingList != unknown {
            holdsAllForMissingList = unknown
        }
        guard started else { return }
        var next = machine.snapshot(revision: revision, exemptHosts: exemptHosts)
        if unknown {
            // "Only the listed ones pass", with nothing listed: the pause then covers every site.
            next.mode = .allowOnlyListed
            next.rules = []
            next.rulesHaveProblems = true
        } else {
            next.rules = expandedRules(next.rules)
        }
        next.dnsResolvers = dnsResolvers
        if listProblems || unusableListLines {
            next.rulesHaveProblems = true
        }
        if let last = lastSnapshot, last == next {
            return
        }
        revision += 1
        next.revision = revision
        lastSnapshot = next
        let sink = sink, previous = sendChain
        sendChain = Task {
            await previous?.value
            await sink.send(next)
        }
    }
}
