import Foundation
import Observation

public enum UpdateRunState: Sendable, Equatable {
    case queued(Int)
    case running
    case succeeded(String)
    case failed(String)
    case cancelled
    case opened
    case terminalOpened
}

/// A single worker owns package manager execution, independently of the view that enqueued it.
@MainActor
@Observable
public final class UpdateQueue {
    public private(set) var pending: [AvailableUpdate] = []
    public private(set) var current: AvailableUpdate?
    public private(set) var states: [String: UpdateRunState] = [:]
    public private(set) var lastOutputLine: String?
    public private(set) var total = 0
    public private(set) var finished = 0

    @ObservationIgnored private let runner: any ProcessRunning
    @ObservationIgnored private var executed: [String: AvailableUpdate] = [:]
    @ObservationIgnored private var worker: Task<Void, Never>?
    @ObservationIgnored private var command: Task<Void, Never>?
    @ObservationIgnored private var executionID: UUID?
    @ObservationIgnored var onDrained: (@MainActor () async -> Void)?

    public init(runner: any ProcessRunning) { self.runner = runner }

    public var isRunning: Bool { current != nil || !pending.isEmpty }

    public func state(for update: AvailableUpdate) -> UpdateRunState? {
        executed[update.id] == update ? states[update.id] : nil
    }

    public func enqueue(_ updates: [AvailableUpdate]) {
        for update in updates where update.action.isBackgroundCommand {
            guard current?.id != update.id, !pending.contains(where: { $0.id == update.id }) else { continue }
            if case .succeeded = state(for: update) { continue }
            if worker == nil { total = 0; finished = 0 }
            executed[update.id] = update
            pending.append(update)
            total += 1
            // Reserve the worker before a second click can reset progress.
            if worker == nil { worker = Task { await self.drain() } }
        }
        updatePositions()
    }

    public func remove(id: String) {
        guard let index = pending.firstIndex(where: { $0.id == id }) else { return }
        pending.remove(at: index)
        states[id] = nil
        executed[id] = nil
        total -= 1
        updatePositions()
    }

    public func cancelRunning() { command?.cancel() }

    public func waitUntilIdle() async { await worker?.value }

    func record(_ state: UpdateRunState?, for update: AvailableUpdate) {
        executed[update.id] = state == nil ? nil : update
        states[update.id] = state
    }

    private func updatePositions() {
        for (index, update) in pending.enumerated() { states[update.id] = .queued(index + 1) }
    }

    private func drain() async {
        while !pending.isEmpty {
            let update = pending.removeFirst()
            current = update
            states[update.id] = .running
            lastOutputLine = nil
            updatePositions()
            let token = UUID()
            executionID = token
            let task = Task { await self.execute(update, token: token) }
            command = task
            await task.value
            command = nil
            executionID = nil
            current = nil
            finished += 1
        }
        lastOutputLine = nil
        worker = nil
        await onDrained?()
    }

    private func execute(_ update: AvailableUpdate, token: UUID) async {
        do {
            try Task.checkCancellation()
            guard case let .command(argv, _) = update.action,
                  let executable = argv.first, !executable.isEmpty
            else { throw UpdateError.invalidOutput("Empty command") }
            let output = try await runner.run(
                executable, arguments: Array(argv.dropFirst()), timeout: 1800,
                onOutput: { [weak self] text in
                    Task { @MainActor in
                        guard let self, self.executionID == token else { return }
                        if let line = text.split(whereSeparator: \.isNewline).last {
                            self.lastOutputLine = String(line.suffix(300))
                        }
                    }
                }
            )
            try Task.checkCancellation()
            let detail = String(
                [output.stdout, output.stderr].filter { !$0.isEmpty }
                    .joined(separator: "\n").suffix(4000)
            ).trimmingCharacters(in: .whitespacesAndNewlines)
            states[update.id] = output.status == 0 ? .succeeded(detail) : .failed(
                detail.isEmpty ? "Exit status: \(output.status)" : detail
            )
        } catch is CancellationError {
            states[update.id] = .cancelled
        } catch {
            states[update.id] = Task.isCancelled ? .cancelled : .failed(String(describing: error))
        }
    }
}
