import Foundation
@testable import GlassWorkCore
import Testing

struct SavedCommandOutputTests {
    private let marker = "[Earlier output truncated]"

    @Test(arguments: ["", "one\ntwo\n", "Привет 👩🏽‍💻\n"])
    func shortOutputIsUnchanged(output: String) {
        #expect(CommandOutput.capped(output, marker: marker) == output)
    }

    @Test func exactByteLimitIsUnchanged() {
        let output = String(repeating: "a", count: CommandOutput.byteLimit)
        #expect(CommandOutput.capped(output, marker: marker) == output)
    }

    @Test func oversizedOutputKeepsTheTailAndOneMarkerWithinTheLimit() {
        let output = String(repeating: "a", count: CommandOutput.byteLimit) + "\nlast line\n"
        let saved = CommandOutput.capped(output, marker: marker)

        #expect(saved.utf8.count == CommandOutput.byteLimit)
        #expect(saved.hasPrefix(marker + "\n"))
        #expect(saved.hasSuffix("\nlast line\n"))
        #expect(saved.components(separatedBy: marker).count == 2)
    }

    @Test(arguments: ["я", "€", "😀", "e\u{301}", "👩🏽‍💻"])
    func cuttingMultibyteTextPreservesValidUTF8(character: String) {
        let output = String(repeating: character, count: 100)
        let prefix = marker + "\n"
        for budget in 0 ... 16 {
            let limit = prefix.utf8.count + budget
            let saved = CommandOutput.capped(output, marker: marker, limit: limit)
            let tail = String(saved.dropFirst(prefix.count))

            #expect(saved.utf8.count <= limit)
            #expect(saved.hasPrefix(prefix))
            #expect(!tail.contains("\u{FFFD}"))
            #expect(Array(output.utf8.suffix(tail.utf8.count)) == Array(tail.utf8))
            #expect(String(data: Data(saved.utf8), encoding: .utf8) == saved)
        }
    }

    @Test func aLocalizedMarkerCountsTowardTheByteLimit() {
        let marker = "[Начало вывода обрезано]"
        let output = String(repeating: "x", count: 200)
        let saved = CommandOutput.capped(output, marker: marker, limit: 100)
        #expect(saved.utf8.count == 100)
        #expect(saved.hasPrefix(marker + "\n"))
    }

    @Test func theOutputActionRefreshesCommands() {
        #expect(WidgetCommand.Action.showCommandOutput(UUID()).affectedKinds == [.commands])
    }
}

@MainActor
struct CommandOutputDeliveryTests {
    private struct Runner: ProcessRunning {
        var stdout = ""
        var stderr = ""
        var timesOut = false

        func run(_: String, arguments _: [String], timeout _: TimeInterval) async throws -> ProcessOutput {
            let output = ProcessOutput(status: 1, stdout: stdout, stderr: stderr)
            if timesOut {
                throw ProcessRunnerError.timedOut("command", output: output)
            }
            return output
        }
    }

    private func activity(runner: Runner) -> ActivityStore {
        ActivityStore(
            store: SnapshotStore(
                directory: FileManager.default.temporaryDirectory
                    .appending(path: "CommandOutputTests-\(UUID().uuidString)")
            ),
            runner: runner
        )
    }

    @Test func theHostReceivesAllOutputWhileTheSnapshotKeepsItsShortTail() async {
        let stdout = String(repeating: "step\n", count: 2000)
        let stderr = "error\n"
        let activity = activity(runner: Runner(stdout: stdout, stderr: stderr))
        let command = UserCommand(name: "Build", command: "build")
        var received: [(UUID, String)] = []
        activity.onCommandOutput = { received.append(($0, $1)) }

        await activity.run(command)
        await activity.run(command)

        #expect(received.count == 2)
        #expect(received.allSatisfy { $0.0 == command.id && $0.1 == stdout + stderr })
        #expect(activity.commandResults[command.id]?.output == CommandResult.capped(stdout + stderr))
        #expect(activity.commandResults[command.id]?.tail == "step\nstep\nstep\nerror")
    }

    @Test func anEmptyRunStillReplacesSavedOutput() async {
        let activity = activity(runner: Runner())
        var received: String?
        activity.onCommandOutput = { _, output in received = output }

        await activity.run(UserCommand(name: "Silent", command: "true"))

        #expect(received == "")
    }

    @Test func aTerminatedRunStillDeliversCapturedOutput() async {
        let activity = activity(runner: Runner(stdout: "working\n", stderr: "interrupted", timesOut: true))
        let command = UserCommand(name: "Build", command: "build")
        var received: String?
        activity.onCommandOutput = { _, output in received = output }

        await activity.run(command)

        #expect(received == "working\ninterrupted")
        #expect(activity.commandResults[command.id]?.status == -1)
        #expect(activity.commandResults[command.id]?.output == received)
    }
}
