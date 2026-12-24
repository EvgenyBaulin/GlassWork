import Foundation
@testable import GlassWorkCore
import Testing

private struct FailingRunner: ProcessRunning {
    let mode: Int

    func run(_ executable: String, arguments: [String], timeout: TimeInterval) async throws -> ProcessOutput {
        #expect(executable == "/fixture/update")
        #expect(arguments == ["install"])
        #expect(timeout == 1800)
        switch mode {
        case 0: throw ProcessRunnerError.timedOut(executable)
        case 1: throw ProcessRunnerError.notFound(executable)
        case 2: throw CocoaError(.fileReadNoPermission)
        case 3: return ProcessOutput(status: 1, stdout: "", stderr: "")
        default: return ProcessOutput(status: 2, stdout: "partial", stderr: "failed")
        }
    }
}

@MainActor
struct UpdateQueueFailureTests {
    @Test(arguments: Array(0 ... 4))
    func failureDrainsQueueAndAllowsRetry(mode: Int) async {
        let queue = UpdateQueue(runner: FailingRunner(mode: mode))
        let row = AvailableUpdate(
            id: "fixture", source: .npm, name: "Fixture", installedVersion: "1", latestVersion: "2",
            action: .command(argv: ["/fixture/update", "install"], needsTerminal: false)
        )
        for _ in 0 ..< 2 {
            queue.enqueue([row, row])
            await queue.waitUntilIdle()
            guard case let .failed(detail) = queue.state(for: row) else {
                Issue.record("Expected failed update")
                return
            }
            #expect(!detail.isEmpty)
            if mode == 3 { #expect(detail == "Exit status: 1") }
            if mode == 4 { #expect(detail == "partial\nfailed") }
            #expect(queue.finished == 1)
            #expect(queue.total == 1)
            #expect(queue.current == nil)
            #expect(queue.pending.isEmpty)
            #expect(!queue.isRunning)
        }
    }
}
