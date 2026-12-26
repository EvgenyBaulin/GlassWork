import Foundation
import Observation

public enum UpdateGroup: String, CaseIterable, Sendable {
    case macOS, appStore, homebrew, apps, developer, tools

    public var sources: Set<UpdateSourceID> {
        switch self {
        case .macOS: [.macOS]
        case .appStore: [.appStore]
        case .homebrew: [.homebrew]
        case .apps: [.sparkle]
        case .developer: [.npm, .pipx, .rustup, .gems]
        case .tools: [.codingTools]
        }
    }
}

/// Shared state for the menu bar, Hub and main window. Updates start only in response to an explicit action.
@MainActor
@Observable
public final class UpdatesModel {
    public let store: UpdatesStore
    public let queue: UpdateQueue
    public var states: [String: UpdateRunState] { queue.states }
    @ObservationIgnored public var openTerminal: (@MainActor ([AvailableUpdate]) async throws -> Void)?
    public private(set) var isOpeningTerminal = false
    public private(set) var isOpeningManual = false
    @ObservationIgnored public var open: (@MainActor (UpdateAction) async throws -> Void)?
    /// Saves "don't show updates for this" from the update list; without it the list does not offer it.
    @ObservationIgnored public var exclude: (@MainActor (AvailableUpdate) -> Void)?

    public init(
        store: UpdatesStore = UpdatesStore(),
        runner: any ProcessRunning = ProcessRunner(environment: UpdateCommandReader.toolEnvironment())
    ) {
        self.store = store
        queue = UpdateQueue(runner: runner)
        queue.onDrained = { [weak self] in await self?.check() }
    }

    public var updates: [AvailableUpdate] { store.updates }

    public var count: Int { updates.count { !isCompleted($0) } }

    public var hasRunningUpdate: Bool { queue.isRunning }

    public func check(only sources: Set<UpdateSourceID>? = nil, ifDue: Bool = false) async {
        guard !hasRunningUpdate, !store.isChecking else { return }
        if ifDue {
            guard !store.isPaused, store.lastCheckDate.map({
                Date().timeIntervalSince($0) >= store.settings.checkInterval
            }) ?? true else { return }
            await store.checkIfDue()
        } else {
            await store.check(only: sources)
        }
        guard !Task.isCancelled else { return }
        // A successful command can leave a package pinned or unchanged. A fresh check is authoritative.
        for update in updates where (sources?.contains(update.source) ?? true)
            && store.errorsBySource[update.source] == nil
        {
            switch state(for: update) {
            case .succeeded, .opened, .terminalOpened: queue.record(nil, for: update)
            default: break
            }
        }
    }

    public func rows(in group: UpdateGroup) -> [AvailableUpdate] {
        updates.filter { group.sources.contains($0.source) }.sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    public func errors(in group: UpdateGroup) -> [(source: UpdateSourceID, message: String)] {
        UpdateSourceID.allCases.compactMap { source in
            guard group.sources.contains(source), store.enabledSources.contains(source),
                  let message = store.errorsBySource[source] else { return nil }
            return (source, message)
        }
    }

    public func state(for update: AvailableUpdate) -> UpdateRunState? {
        queue.state(for: update)
    }

    public func isCompleted(_ update: AvailableUpdate) -> Bool {
        if case .succeeded = state(for: update) { return true }
        return false
    }

    public var backgroundUpdates: [AvailableUpdate] {
        eligibleUpdates.filter(\.action.isBackgroundCommand)
    }

    public var terminalUpdates: [AvailableUpdate] {
        eligibleUpdates.filter {
            if case let .command(argv, _) = $0.action {
                return argv.first.map { !$0.isEmpty } == true && !$0.action.isBackgroundCommand
            }
            return false
        }
    }

    public var manualUpdates: [AvailableUpdate] {
        eligibleUpdates.filter {
            if case .command = $0.action { return false }
            return true
        }
    }

    private var eligibleUpdates: [AvailableUpdate] {
        updates.filter { update in
            guard update.source != .macOS, !isCompleted(update) else { return false }
            switch state(for: update) {
            case .queued, .running, .opened, .terminalOpened: return false
            default: return true
            }
        }.sorted {
            let left = Self.batchPriority($0), right = Self.batchPriority($1)
            return left == right ? $0.id < $1.id : left < right
        }
    }

    private static func batchPriority(_ update: AvailableUpdate) -> Int {
        switch update.source {
        case .homebrew: update.id.hasPrefix("brew:cask:") ? 1 : 0
        case .npm: 2
        case .pipx: 3
        case .gems: 4
        case .rustup: 5
        case .codingTools: 6
        default: 7
        }
    }

    public func canUpdateAll(source: UpdateSourceID) -> Bool {
        backgroundUpdates.contains { $0.source == source }
    }

    public func runAll(source: UpdateSourceID? = nil) async {
        guard !store.isChecking else { return }
        queue.enqueue(backgroundUpdates.filter { source == nil || $0.source == source })
        await queue.waitUntilIdle()
    }

    public func runAllInTerminal() async {
        guard !store.isChecking, !isOpeningTerminal, let openTerminal else { return }
        let pending = terminalUpdates
        guard !pending.isEmpty else { return }
        isOpeningTerminal = true
        defer { isOpeningTerminal = false }
        for update in pending { queue.record(.running, for: update) }
        do {
            try await openTerminal(pending)
            for update in pending { queue.record(.terminalOpened, for: update) }
        } catch {
            for update in pending { queue.record(.failed(String(describing: error)), for: update) }
        }
    }

    public func openAll() async {
        guard !isOpeningManual else { return }
        isOpeningManual = true
        defer { isOpeningManual = false }
        for update in manualUpdates { await run(update) }
    }

    public func run(_ update: AvailableUpdate) async {
        guard !store.isChecking, !isCompleted(update), updates.contains(update) else { return }
        switch state(for: update) {
        case .queued, .running: return
        default: break
        }
        if update.action.isBackgroundCommand {
            queue.enqueue([update])
            await queue.waitUntilIdle()
            return
        }
        queue.record(.running, for: update)
        do {
            guard let open else { throw UpdateError.invalidOutput("Action unavailable") }
            try await open(update.action)
            if case .command = update.action {
                queue.record(.terminalOpened, for: update)
            } else {
                queue.record(.opened, for: update)
            }
        } catch {
            queue.record(.failed(String(describing: error)), for: update)
        }
    }
}
