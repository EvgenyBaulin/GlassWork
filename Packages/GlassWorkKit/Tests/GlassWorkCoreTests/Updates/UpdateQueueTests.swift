import Foundation
@testable import GlassWorkCore
import Testing

/// A command stays suspended until the test completes it or cancels its task.
actor QueuedUpdateRunner: ProcessRunning {
    private var waiting: [UUID: CheckedContinuation<ProcessOutput, any Error>] = [:]
    private var order: [UUID] = []
    var calls: [String] = []
    var active = 0
    var peak = 0
    var cancellations = 0

    func run(_ executable: String, arguments: [String], timeout: TimeInterval) async throws -> ProcessOutput {
        try await run(executable, arguments: arguments, timeout: timeout, onOutput: { _ in })
    }

    func run(
        _ executable: String, arguments _: [String], timeout _: TimeInterval,
        onOutput: @escaping @Sendable (String) -> Void
    ) async throws -> ProcessOutput {
        try Task.checkCancellation()
        let token = UUID()
        calls.append(executable)
        active += 1
        peak = max(peak, active)
        defer { active -= 1 }
        onOutput("Downloading…\nInstalling package")
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                waiting[token] = continuation
                order.append(token)
                if Task.isCancelled { cancel(token) }
            }
        } onCancel: {
            Task { await self.cancel(token) }
        }
    }

    private func cancel(_ token: UUID) {
        guard let continuation = waiting.removeValue(forKey: token) else { return }
        order.removeAll { $0 == token }
        cancellations += 1
        continuation.resume(throwing: CancellationError())
    }

    func finish(status: Int32 = 0) {
        guard !order.isEmpty else { return }
        waiting.removeValue(forKey: order.removeFirst())?.resume(returning: ProcessOutput(
            status: status, stdout: status == 0 ? "Done" : "", stderr: status == 0 ? "" : "Network unavailable"
        ))
    }
}

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct UpdateQueueTests {
    private func row(_ id: String) -> AvailableUpdate {
        AvailableUpdate(
            id: id, source: .npm, name: id, installedVersion: "1", latestVersion: "2",
            action: .command(argv: ["/test/" + id], needsTerminal: false)
        )
    }

    private func waitForCalls(_ count: Int, runner: QueuedUpdateRunner) async throws {
        for _ in 0 ..< 10000 {
            if await runner.calls.count >= count { return }
            await Task.yield()
        }
        Issue.record("The queue did not start the expected command")
        throw CancellationError()
    }

    @Test func fifoDeduplicatesAndReportsLiveOutput() async throws {
        let runner = QueuedUpdateRunner()
        let queue = UpdateQueue(runner: runner)
        let first = row("a"), second = row("b"), third = row("c")
        queue.enqueue([first, second, first, third])
        try await waitForCalls(1, runner: runner)
        queue.enqueue([first, second])
        #expect(queue.pending.map(\.id) == ["b", "c"])
        #expect(queue.state(for: second) == .queued(1))
        #expect(queue.state(for: third) == .queued(2))
        #expect(queue.total == 3)
        for _ in 0 ..< 1000 where queue.lastOutputLine == nil { await Task.yield() }
        #expect(queue.lastOutputLine == "Installing package")
        await runner.finish()
        try await waitForCalls(2, runner: runner)
        #expect(queue.state(for: first) == .succeeded("Done"))
        #expect(queue.state(for: third) == .queued(1))
        queue.enqueue([first])
        await runner.finish()
        try await waitForCalls(3, runner: runner)
        #expect(queue.finished == 2)
        await runner.finish()
        await queue.waitUntilIdle()
        #expect(await runner.calls == ["/test/a", "/test/b", "/test/c"])
        #expect(await runner.peak == 1)
        #expect(!queue.isRunning)
    }

    @Test func removingQueuedItemRenumbersAndNeverRunsIt() async throws {
        let runner = QueuedUpdateRunner()
        let queue = UpdateQueue(runner: runner)
        let first = row("a"), second = row("b"), third = row("c")
        queue.enqueue([first, second, third])
        try await waitForCalls(1, runner: runner)
        queue.remove(id: first.id)
        queue.remove(id: second.id)
        #expect(queue.state(for: second) == nil)
        #expect(queue.state(for: third) == .queued(1))
        #expect(queue.total == 2)
        await runner.finish()
        try await waitForCalls(2, runner: runner)
        await runner.finish()
        await queue.waitUntilIdle()
        #expect(await runner.calls == ["/test/a", "/test/c"])
    }

    @Test func cancellationWaitsForTerminationThenContinues() async throws {
        let runner = QueuedUpdateRunner()
        let queue = UpdateQueue(runner: runner)
        let first = row("a"), second = row("b")
        queue.enqueue([first, second])
        try await waitForCalls(1, runner: runner)
        queue.cancelRunning()
        try await waitForCalls(2, runner: runner)
        #expect(queue.state(for: first) == .cancelled)
        #expect(await runner.cancellations == 1)
        #expect(await runner.peak == 1)
        await runner.finish()
        await queue.waitUntilIdle()
    }

    @Test func failureContinuesAndRetryRunsAgain() async throws {
        let runner = QueuedUpdateRunner()
        let queue = UpdateQueue(runner: runner)
        let first = row("a"), second = row("b")
        var drains = 0
        queue.onDrained = { drains += 1 }
        queue.enqueue([first, second])
        try await waitForCalls(1, runner: runner)
        await runner.finish(status: 1)
        try await waitForCalls(2, runner: runner)
        #expect(queue.state(for: first) == .failed("Network unavailable"))
        queue.enqueue([first])
        await runner.finish()
        try await waitForCalls(3, runner: runner)
        await runner.finish()
        await queue.waitUntilIdle()
        #expect(queue.state(for: first) == .succeeded("Done"))
        #expect(await runner.calls == ["/test/a", "/test/b", "/test/a"])
        #expect(drains == 1)
    }
}
