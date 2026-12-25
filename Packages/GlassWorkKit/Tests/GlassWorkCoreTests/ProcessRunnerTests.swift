import Foundation
@testable import GlassWorkCore
import Testing

struct ProcessRunnerTests {
    @Test func returnsOutputAndStatus() async throws {
        let output = try await ProcessRunner().run(
            "/bin/sh",
            arguments: ["-c", "echo out; echo err >&2; exit 3"],
            timeout: 5
        )
        #expect(output == ProcessOutput(status: 3, stdout: "out\n", stderr: "err\n"))
    }

    @Test func timeoutEndsALongCommandOnTime() async {
        let start = Date()
        await #expect(throws: ProcessRunnerError.self) {
            _ = try await ProcessRunner().run("/bin/sleep", arguments: ["600"], timeout: 0.3)
        }
        // Far under the child's 600 s, with room for a busy machine: the point is that it did not wait for it.
        #expect(Date().timeIntervalSince(start) < 300)
    }

    @Test func aCommandThatIgnoresTermIsKilled() async {
        let runner = ProcessRunner(outputLimit: 1024, killGrace: 0.3, pipeGrace: 0.2)
        let start = Date()
        await #expect(throws: ProcessRunnerError.self) {
            _ = try await runner.run("/bin/sh", arguments: ["-c", "trap '' TERM; while :; do :; done"], timeout: 0.3)
        }
        // The loop never ends by itself; the bound only has to be far above any scheduling delay.
        #expect(Date().timeIntervalSince(start) < 300)
    }

    @Test func aChildHoldingThePipeDoesNotHangTheCall() async throws {
        let runner = ProcessRunner(outputLimit: 1024, killGrace: 0.3, pipeGrace: 0.3)
        let start = Date()
        let output = try await runner.run("/bin/sh", arguments: ["-c", "sleep 600 & echo $!"], timeout: 120)
        let child = try #require(pid_t(output.stdout.trimmingCharacters(in: .whitespacesAndNewlines)))
        kill(child, SIGTERM)
        #expect(Date().timeIntervalSince(start) < 300)
    }

    @Test func timedOutErrorCarriesCappedOutput() async {
        let runner = ProcessRunner(outputLimit: 1000)
        do {
            _ = try await runner.run("/usr/bin/yes", arguments: [], timeout: 0.5)
            Issue.record("expected a timeout")
        } catch let ProcessRunnerError.timedOut(_, output) {
            #expect((output?.stdout.utf8.count ?? 0) > 0)
            #expect((output?.stdout.utf8.count ?? 0) <= 1000)
        } catch {
            Issue.record("unexpected \(error)")
        }
    }

    @Test func aFullStderrDoesNotStallStdout() async throws {
        let line = String(repeating: "x", count: 70)
        let script = "i=0; while [ $i -lt 3000 ]; do echo \(line) >&2; i=$((i+1)); done; echo done"
        let output = try await ProcessRunner().run("/bin/sh", arguments: ["-c", script], timeout: 10)
        #expect(output.stdout == "done\n")
    }
}
