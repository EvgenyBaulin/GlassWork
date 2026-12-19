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

public enum UpdateRunState: Sendable, Equatable {
    case running
    case succeeded(String)
    case failed(String)
    case opened
    case terminalOpened
}

/// Shared state for the menu bar, Hub and main window. Only `run` starts an update.
@MainActor
@Observable
public final class UpdatesModel {
    public let store: UpdatesStore
    public private(set) var states: [String: UpdateRunState] = [:]
    @ObservationIgnored private var executedUpdates: [String: AvailableUpdate] = [:]
    @ObservationIgnored private let runner: any ProcessRunning
    @ObservationIgnored public var open: (@MainActor (UpdateAction) async throws -> Void)?

    public init(
        store: UpdatesStore = UpdatesStore(),
        runner: any ProcessRunning = ProcessRunner(environment: UpdateCommandReader.toolEnvironment())
    ) {
        self.store = store
        self.runner = runner
    }

    public var updates: [AvailableUpdate] { store.updates }

    public var count: Int { updates.count { !isCompleted($0) } }

    public var hasRunningUpdate: Bool { states.values.contains(.running) }

    public func check(only sources: Set<UpdateSourceID>? = nil, ifDue: Bool = false) async {
        guard !hasRunningUpdate, !store.isChecking else { return }
        if ifDue {
            guard !store.isPaused, store.lastCheckDate.map({
                Date().timeIntervalSince($0) >= UpdatesStore.checkInterval
            }) ?? true else { return }
            await store.checkIfDue()
        } else {
            await store.check(only: sources)
        }
        guard !Task.isCancelled else { return }
        // A successful command can leave a package pinned or unchanged. A fresh check is authoritative.
        for update in updates where (sources?.contains(update.source) ?? true)
            && store.errorsBySource[update.source] == nil && isCompleted(update)
        {
            states[update.id] = nil
            executedUpdates[update.id] = nil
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
        executedUpdates[update.id] == update ? states[update.id] : nil
    }

    public func isCompleted(_ update: AvailableUpdate) -> Bool {
        if case .succeeded = state(for: update) { return true }
        return false
    }

    public func canUpdateAll(source: UpdateSourceID) -> Bool {
        let rows = updates.filter { $0.source == source && !isCompleted($0) }
        return !rows.isEmpty && rows.allSatisfy(\.action.isBackgroundCommand)
    }

    public func runAll(source: UpdateSourceID) async {
        guard !hasRunningUpdate, !store.isChecking, canUpdateAll(source: source) else { return }
        let pending = updates.filter { $0.source == source && !isCompleted($0) }
        // Serial execution avoids overlapping package manager locks.
        for update in pending {
            guard !Task.isCancelled else { break }
            await run(update)
            if case .failed = state(for: update) { break }
        }
    }

    public func run(_ update: AvailableUpdate) async {
        guard !hasRunningUpdate, !store.isChecking, !isCompleted(update), updates.contains(update) else { return }
        executedUpdates[update.id] = update
        states[update.id] = .running
        do {
            if case let .command(argv, _) = update.action, update.action.isBackgroundCommand {
                guard let executable = argv.first, !executable.isEmpty else {
                    throw UpdateError.invalidOutput("Empty command")
                }
                let result = try await runner.run(executable, arguments: Array(argv.dropFirst()), timeout: 1800)
                let output = [result.stdout, result.stderr].filter { !$0.isEmpty }.joined(separator: "\n")
                let detail = String(output.suffix(4000)).trimmingCharacters(in: .whitespacesAndNewlines)
                states[update.id] = result.status == 0 ? .succeeded(detail) : .failed(
                    detail.isEmpty
                        ? "Exit status: \(result.status)" : detail
                )
            } else {
                guard let open else { throw UpdateError.invalidOutput("Action unavailable") }
                try await open(update.action)
                if case .command = update.action {
                    states[update.id] = .terminalOpened
                } else {
                    states[update.id] = .opened
                }
            }
        } catch {
            states[update.id] = .failed(String(describing: error))
        }
    }
}

public extension UpdateAction {
    var isBackgroundCommand: Bool {
        guard case let .command(argv, needsTerminal) = self, let executable = argv.first else { return false }
        return !needsTerminal && !argv.isEmpty && URL(filePath: executable).lastPathComponent != "sudo"
    }

    /// Each argument is one shell word, including quotes, newlines and shell substitutions in names.
    static func terminalScript(argv: [String]) -> String {
        let command = argv.map { "'" + $0.replacingOccurrences(of: "'", with: "'\\''") + "'" }
            .joined(separator: " ")
        let cleanup = "/bin/rm -f -- \"$0\"\n/bin/rmdir -- \"${0:h}\" 2>/dev/null\n"
        return "#!/bin/zsh\n" + command + "\nresult=$?\n" + cleanup + "exit $result\n"
    }
}
