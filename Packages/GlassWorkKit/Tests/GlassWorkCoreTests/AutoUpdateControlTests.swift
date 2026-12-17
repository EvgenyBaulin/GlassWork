import Foundation
@testable import GlassWorkCore
import Testing

struct AutoUpdateControlTests {
    @Test func unknownCheckoutCannotStartAnyOperation() {
        for operation in [AutoUpdateOperation.enable, .disable, .rebuild] {
            var state = AutoUpdateControlState()
            let began1 = state.begin(operation, hasCheckout: false)

            #expect(!began1)
            #expect(!state.isBusy)
            #expect(state.result == nil)
        }
    }

    @Test func rebuildingBlocksDuplicateBuildsAndAgentChanges() {
        var state = AutoUpdateControlState()
        let began2 = state.begin(.rebuild, hasCheckout: true)

        #expect(began2)
        #expect(state.isBuilding)
        let began3 = state.begin(.rebuild, hasCheckout: true)

        #expect(!began3)
        let began4 = state.begin(.disable, hasCheckout: true)

        #expect(!began4)
        #expect(state.operation == .rebuild)
        state.finish(.succeeded)
        #expect(!state.isBusy)
        #expect(state.result == .succeeded)
        let began5 = state.begin(.disable, hasCheckout: true)

        #expect(began5)
        #expect(!state.isBuilding)
        #expect(state.result == nil)
    }

    @Test(arguments: [AutoUpdateResult.succeeded, .failed, .timedOut])
    func completionReleasesControlsAndKeepsTheResult(result: AutoUpdateResult) {
        var state = AutoUpdateControlState()
        let began6 = state.begin(.enable, hasCheckout: true)

        #expect(began6)
        state.finish(result)
        #expect(!state.isBusy)
        #expect(state.result == result)
        state.finish(.failed)
        #expect(state.result == result)
    }

    @Test func checkoutDiscoveryRequiresARealRepositoryAndSkipsMissingCandidates() {
        let root = "/Source/Glass Work"
        let files = Set([root + "/scripts/auto-update.sh", root + "/Makefile", root + "/.git"])
        let found = AutoUpdate.sourceCheckout(candidates: ["", "relative", "/Missing", root], exists: files.contains)
        #expect(found?.path == root)
        #expect(AutoUpdate.sourceCheckout(candidates: [root], exists: { $0 != root + "/.git" }) == nil)
    }

    @Test func commandsReuseTheScriptAndForceOnlyManualBuilds() {
        let root = URL(filePath: "/Source/Glass Work")
        let script = "/Source/Glass Work/scripts/auto-update.sh"
        #expect(AutoUpdateCommand(checkout: root, operation: .enable).arguments == [script, "enable"])
        #expect(AutoUpdateCommand(checkout: root, operation: .disable).arguments == [script, "disable"])
        let rebuild = AutoUpdateCommand(checkout: root, operation: .rebuild)
        #expect(rebuild.arguments == [script, "run", "--force"])
        #expect(rebuild.timeout == 3600)
        #expect(AutoUpdateCommand(checkout: root, operation: .enable).timeout == 30)
    }

    @Test func executesThroughTheRunnerWithAnArgumentArrayAndTimeout() async {
        let runner = UpdateRunner(response: .success(ProcessOutput(status: 0, stdout: "", stderr: "")))
        let command = AutoUpdateCommand(checkout: URL(filePath: "/Source/Glass Work"), operation: .enable)
        #expect(await command.run(using: runner) == .succeeded)
        #expect(await runner.executable == "/bin/bash")
        #expect(await runner.arguments == command.arguments)
        #expect(await runner.timeout == 30)
    }

    @Test func nonzeroExitAndRunnerErrorsAreReported() async {
        let command = AutoUpdateCommand(checkout: URL(filePath: "/Source"), operation: .rebuild)
        let failed = UpdateRunner(response: .success(ProcessOutput(status: 1, stdout: "", stderr: "failed")))
        #expect(await command.run(using: failed) == .failed)
        let timedOut = UpdateRunner(response: .failure(.timedOut("/bin/bash")))
        #expect(await command.run(using: timedOut) == .timedOut)
        let missing = UpdateRunner(response: .failure(.notFound("/bin/bash")))
        #expect(await command.run(using: missing) == .failed)
    }
}

private actor UpdateRunner: ProcessRunning {
    let response: Result<ProcessOutput, ProcessRunnerError>
    private(set) var executable: String?
    private(set) var arguments: [String]?
    private(set) var timeout: TimeInterval?

    init(response: Result<ProcessOutput, ProcessRunnerError>) {
        self.response = response
    }

    func run(_ executable: String, arguments: [String], timeout: TimeInterval) async throws -> ProcessOutput {
        self.executable = executable
        self.arguments = arguments
        self.timeout = timeout
        return try response.get()
    }
}
