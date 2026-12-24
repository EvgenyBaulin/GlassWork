import Foundation
import Observation
import Synchronization

/// Live data for the screen time, commands, endpoints and GitHub widgets.
@MainActor
@Observable
public final class ActivityStore {
    public private(set) var screenTime: ScreenTimeLog
    public private(set) var commandResults: [UUID: CommandResult] = [:]
    public private(set) var running: Set<UUID> = []
    /// When each running command started, for the elapsed time a widget counts up.
    public private(set) var runStarts: [UUID: Date] = [:]
    /// Longer-term numbers per endpoint: uptime, percentiles and the last day's bars.
    public private(set) var endpointHistory: [UUID: EndpointHistory] = [:]
    /// Checks are paused without a connection, so the results shown are the previous ones.
    public private(set) var endpointsOffline = false
    public private(set) var endpointChecks: [UUID: [EndpointCheck]] = [:]
    /// The addresses of the last round of checks, for the Dock's Endpoints card.
    public var displayOptions = DeveloperDisplayOptions()
    public private(set) var watchedEndpoints: [Endpoint] = []
    public private(set) var rawReviews: [PullRequest] = []
    public private(set) var reviews: [PullRequest] {
        get { rawReviews.filter { displayOptions.includes(repository: $0.repository) } }
        set { rawReviews = newValue }
    }

    public private(set) var reviewedDays: [ReviewDay]?
    public private(set) var rawRuns: [WorkflowRun] = []
    public private(set) var runs: [WorkflowRun] {
        get { rawRuns.filter { displayOptions.includes(repository: $0.repository) } }
        set { rawRuns = newValue }
    }

    public private(set) var contributions: [ContributionDay] = []
    public private(set) var contributionSummary: ContributionSummary?
    public private(set) var rawGitHub: WidgetGitHub?
    public private(set) var github: WidgetGitHub? {
        get { rawGitHub.map { displayOptions.github($0) } }
        set { rawGitHub = newValue }
    }

    /// Why the GitHub widgets have nothing to show, when they do not.
    public private(set) var githubAccess: WidgetGitHub.Access = .ready
    /// False when `gh` is missing or not signed in.
    public private(set) var githubAvailable = true

    @ObservationIgnored private let store: SnapshotStore
    /// Reports the exit status when `gh` fails, for the diagnostic log.
    @ObservationIgnored public var onGitHubFailed: ((Int32) -> Void)?

    /// Called after the data was deleted, so widgets can be written again at once.
    @ObservationIgnored public var onScreenTimeReset: (() -> Void)?

    /// Lets the host save output without putting it into the widget snapshot.
    @ObservationIgnored public var onCommandOutput: ((UUID, String) -> Void)?

    @ObservationIgnored private let runner: ProcessRunning
    @ObservationIgnored private let locateGH: @Sendable () -> String?
    @ObservationIgnored private let probe: @Sendable (Endpoint) async -> EndpointCheck?
    @ObservationIgnored private var endpointNetworkAvailable = true
    @ObservationIgnored private var endpointsNeedCheck = false
    @ObservationIgnored private var endpointNetworkRevision = 0
    @ObservationIgnored private var lastRunsRead: Date?
    @ObservationIgnored private var currentApp: String?
    @ObservationIgnored private var currentSince = Date()
    @ObservationIgnored private var pausedSince: Date?
    /// Process IDs of the commands this store started, and only those: a stop never signals anything else.
    @ObservationIgnored private let startedProcesses = StartedProcesses()
    @ObservationIgnored private var stopRequested: Set<UUID> = []

    private static let historyLimit = 30
    static let endpointHistoryKey = "endpointHistory"
    /// Every repository costs a call, and this runs from a widget refresh, so the list stays short.
    private static let repositoryLimit = 5
    /// Enough per repository to cover a week of runs for the success rate.
    private static let runsPerRepository = 20
    /// Runs are kept for a week, so the success rate has something to count, up to this many.
    private static let runLimit = 200
    private static let runHistory: TimeInterval = 7 * 86400
    private static let runFields = "databaseId,displayTitle,headBranch,status,conclusion,createdAt,startedAt,updatedAt"
    private static let idleRunsInterval: TimeInterval = 300
    /// A run under way is what someone is waiting for, so it is checked more often.
    private static let activeRunsInterval: TimeInterval = 60

    public init(
        store: SnapshotStore = SnapshotStore(),
        runner: ProcessRunning = ProcessRunner(),
        locateGH: @escaping @Sendable () -> String? = { ToolLocator.find("gh") },
        probe: @escaping @Sendable (Endpoint) async -> EndpointCheck? = { await EndpointChecker.probe($0) }
    ) {
        self.probe = probe
        self.store = store
        self.runner = runner
        self.locateGH = locateGH
        screenTime = store.read(ScreenTimeLog.self, for: ScreenTimeLog.key) ?? ScreenTimeLog()
        endpointHistory = store.read([UUID: EndpointHistory].self, for: Self.endpointHistoryKey) ?? [:]
    }

    /// Credits the time to the app that was in front and starts the next one's clock.
    public func appBecameActive(_ name: String?, category: AppCategory? = nil, at date: Date = Date()) {
        creditCurrentApp(at: date)
        if let name, let category {
            screenTime.categories[name] = category
        }
        currentApp = name
        currentSince = date
    }

    /// Counts the time so far without changing the app, so widgets see a long session as it runs.
    public func flushScreenTime(at date: Date = Date()) {
        creditCurrentApp(at: date)
        currentSince = date
    }

    /// The screen locked or went to sleep: the time from here on is not at the Mac.
    public func screenWentAway(at date: Date = Date()) {
        guard pausedSince == nil else { return }
        creditCurrentApp(at: date)
        pausedSince = date
    }

    public func screenCameBack(at date: Date = Date()) {
        guard let start = pausedSince else { return }
        pausedSince = nil
        currentSince = date
        screenTime.recordBreak(from: start, to: date)
        try? store.write(screenTime, for: ScreenTimeLog.key)
    }

    /// Counts what was in front up to now first, so the time before the change keeps the old rules.
    public func configureScreenTime(dayStartHour: Int, excluded: Set<String>, at date: Date = Date()) {
        let hour = min(max(dayStartHour, 0), 6)
        guard hour != screenTime.dayStartHour || excluded != screenTime.excluded else { return }
        creditCurrentApp(at: date)
        currentSince = date
        screenTime.dayStartHour = hour
        screenTime.excluded = excluded
        try? store.write(screenTime, for: ScreenTimeLog.key)
    }

    /// Deletes the days kept so far. The exclusions and the day start stay: they are settings, not data.
    public func resetScreenTime(at date: Date = Date()) {
        var empty = ScreenTimeLog()
        empty.dayStartHour = screenTime.dayStartHour
        empty.excluded = screenTime.excluded
        screenTime = empty
        currentSince = date
        // Away from the Mac now: the break counts from the reset, not from before it.
        if pausedSince != nil {
            pausedSince = date
        }
        try? store.write(screenTime, for: ScreenTimeLog.key)
        onScreenTimeReset?()
    }

    private func creditCurrentApp(at date: Date) {
        guard let currentApp, pausedSince == nil else { return }
        screenTime.record(app: currentApp, seconds: date.timeIntervalSince(currentSince), at: date)
        try? store.write(screenTime, for: ScreenTimeLog.key)
    }

    /// A second click while it runs does nothing: a command must not start twice by accident.
    public func run(_ command: UserCommand, at date: Date = Date()) async {
        guard running.insert(command.id).inserted else { return }
        runStarts[command.id] = date
        let processes = startedProcesses
        let id = command.id
        var result = await CommandRunner.run(command, using: runner, onOutput: { [weak self] output in
            await self?.receiveCommandOutput(output, for: id)
        }) { pid in processes.set(pid, for: id) }
        processes.remove(id)
        if stopRequested.remove(id) != nil {
            result.wasStopped = true
        }
        commandResults[id] = result
        running.remove(id)
        runStarts[id] = nil
    }

    private func receiveCommandOutput(_ output: String, for id: UUID) {
        onCommandOutput?(id, output)
    }

    /// Asks a command that this app started to end, with SIGTERM. Does nothing for any other process.
    @discardableResult
    public func stop(_ id: UUID) -> Bool {
        guard running.contains(id), let pid = startedProcesses.pid(for: id), pid > 1 else { return false }
        stopRequested.insert(id)
        return kill(pid, SIGTERM) == 0
    }

    /// The addresses in Settings, so a card can list them before the first check.
    public func watch(_ endpoints: [Endpoint]) {
        watchedEndpoints = endpoints
    }

    /// The app supplies path availability so checks do not mistake a disconnected Mac for a failed site.
    public func setEndpointNetworkAvailable(_ available: Bool) {
        guard available != endpointNetworkAvailable else { return }
        endpointNetworkAvailable = available
        endpointNetworkRevision += 1
        endpointsOffline = !available
        if available {
            endpointsNeedCheck = true
        }
    }

    /// - Parameter force: Ignores intervals for Check now, but still pauses without a network path.
    public func check(_ endpoints: [Endpoint], at date: Date = Date(), force: Bool = false) async {
        watchedEndpoints = endpoints
        guard endpointNetworkAvailable else { return }
        let revision = endpointNetworkRevision
        let checkAll = force || endpointsNeedCheck
        endpointsNeedCheck = false
        for endpoint in endpoints
            where checkAll || endpoint.isDue(lastCheck: endpointChecks[endpoint.id]?.last?.date, at: date)
        {
            let result = await probe(endpoint)
            // A path change during a probe makes its answer unreliable, even if a new path is already up.
            guard revision == endpointNetworkRevision else { return }
            // Offline, nothing is learnt about the site: the previous results stay and the endpoint is not
            // declared down.
            guard let result else {
                endpointsOffline = true
                return
            }
            endpointsOffline = false
            endpointChecks[endpoint.id, default: []].append(result)
            endpointChecks[endpoint.id] = endpointChecks[endpoint.id]?.suffix(Self.historyLimit).map(\.self)
            endpointHistory[endpoint.id, default: EndpointHistory()]
                .record(result, isUp: result.isUp(expected: endpoint.expectedStatus))
        }
        let known = Set(endpoints.map(\.id))
        endpointHistory = endpointHistory.filter { known.contains($0.key) }
        try? store.write(endpointHistory, for: Self.endpointHistoryKey)
    }

    public func endpointStats(at date: Date = Date()) -> [UUID: EndpointStats] {
        endpointHistory.mapValues { $0.stats(at: date) }
    }

    /// - Parameters:
    ///   - includesDigest: Adds the query behind the GitHub widget, which costs one more call.
    ///   - includesRuns: Only the Actions widget needs runs, and they cost a call per repository.
    public func refreshGitHub(
        includesDigest: Bool = false,
        includesRuns: Bool = false,
        at date: Date = Date()
    ) async {
        guard let tool = locateGH() else {
            githubAvailable = false
            githubAccess = .notInstalled
            github = WidgetGitHub(access: .notInstalled)
            return
        }
        let fields = "title,repository,number,url,updatedAt,createdAt"
        let review = ["search", "prs", "--review-requested=@me", "--state=open", "--json", fields]
        let output = try? await runner.run(tool, arguments: review, timeout: 20)
        guard let output, output.status == 0 else {
            githubAvailable = false
            githubAccess = .notSignedIn
            github = WidgetGitHub(access: .notSignedIn)
            onGitHubFailed?(output?.status ?? -1)
            return
        }
        githubAvailable = true
        githubAccess = .ready
        reviews = GitHubParser.pullRequests(Data(output.stdout.utf8))
        await addRequestDates(tool)
        if let days = await ReviewHistoryCollector(runner: runner).read(tool: tool, at: date) {
            reviewedDays = days
        }
        let query = GitHubParser.contributionsQuery
        let graph = try? await runner.run(tool, arguments: ["api", "graphql", "-f", "query=\(query)"], timeout: 20)
        let graphData = Data((graph?.stdout ?? "").utf8)
        contributions = GitHubParser.contributions(graphData)
        contributionSummary = GitHubParser.contributionSummary(graphData)
        if includesDigest {
            await refreshDigest(tool: tool, at: date)
        }
        if includesRuns {
            await refreshRuns(tool, at: date)
        }
    }

    /// The wait counts from the request, which `gh search prs` does not report. A failed call keeps the opening date.
    private func addRequestDates(_ tool: String) async {
        let arguments = ["api", "graphql", "-f", "query=\(GitHubParser.reviewRequestQuery)"]
        let answer = try? await runner.run(tool, arguments: arguments, timeout: 20)
        guard let answer, answer.status == 0 else { return }
        let dates = GitHubParser.reviewRequestDates(Data(answer.stdout.utf8))
        for index in rawReviews.indices {
            rawReviews[index].requestedAt = dates[rawReviews[index].url]
        }
    }

    /// A failed call leaves the last good lists on the widget.
    private func refreshDigest(tool: String, at date: Date) async {
        let arguments = ["api", "graphql", "-f", "query=\(GitHubParser.digestQuery)"]
        let answer = try? await runner.run(tool, arguments: arguments, timeout: 20)
        if let digest = GitHubParser.digest(Data((answer?.stdout ?? "").utf8)) {
            github = WidgetGitHub(requested: digest.requested, mine: digest.mine, updatedAt: date)
        } else if github?.access != .ready {
            github = WidgetGitHub()
        }
    }

    /// The latest runs across the repositories pushed to most recently. `gh run list` works on one repository
    /// at a time and the app has no working folder, so `gh` is asked which ones those are: no local file is read.
    private func refreshRuns(_ tool: String, at date: Date) async {
        let isActive = rawRuns.contains { $0.state == .running }
        let interval = isActive ? Self.activeRunsInterval : Self.idleRunsInterval
        if let lastRunsRead, date.timeIntervalSince(lastRunsRead) < interval {
            return
        }
        lastRunsRead = date
        let list = ["api", "user/repos?sort=pushed&per_page=\(Self.repositoryLimit)", "--jq", ".[].full_name"]
        let repositories = try? await runner.run(tool, arguments: list, timeout: 20)
        guard let repositories, repositories.status == 0 else {
            onGitHubFailed?(repositories?.status ?? -1)
            return
        }
        var fresh: [WorkflowRun] = []
        for repository in GitHubParser.repositories(repositories.stdout) {
            let arguments = [
                "run", "list", "--repo", repository,
                "--limit", String(Self.runsPerRepository), "--json", Self.runFields,
            ]
            // One repository without Actions, or one that fails, must not cost the others.
            if let output = try? await runner.run(tool, arguments: arguments, timeout: 20), output.status == 0 {
                fresh += GitHubParser.workflowRuns(Data(output.stdout.utf8), repository: repository)
            }
        }
        // Runs read earlier stay for a week unless the new answer has them again, so the rate has a week to count.
        let known = Set(fresh.map(\.id))
        let cutoff = date.addingTimeInterval(-Self.runHistory)
        let kept = rawRuns.filter { !known.contains($0.id) && $0.createdAt >= cutoff }
        runs = Array((fresh + kept).sorted { $0.createdAt > $1.createdAt }.prefix(Self.runLimit))
    }
}

/// Process IDs of started commands, behind a lock because the runner reports them from another thread.
final class StartedProcesses: Sendable {
    private let pids = Mutex<[UUID: Int32]>([:])

    func set(_ pid: Int32, for id: UUID) {
        pids.withLock { $0[id] = pid }
    }

    func pid(for id: UUID) -> Int32? {
        pids.withLock { $0[id] }
    }

    func remove(_ id: UUID) {
        pids.withLock { $0[id] = nil }
    }
}
