import Foundation
@testable import GlassWorkCore
import Synchronization
import Testing

struct EndpointHistoryTests {
    private let noon = Date(timeIntervalSince1970: 1_800_000_000)

    private func check(at date: Date, status: Int?, milliseconds: Double?) -> EndpointCheck {
        EndpointCheck(date: date, status: status, milliseconds: milliseconds)
    }

    @Test func countsUptimeAndPercentilesOverTheLastDay() {
        var history = EndpointHistory()
        for minute in 0 ..< 20 {
            let healthy = minute != 5
            let moment = noon.addingTimeInterval(Double(minute) * 60)
            history.record(
                check(at: moment, status: healthy ? 200 : 503, milliseconds: Double(100 + minute)),
                isUp: healthy
            )
        }

        let stats = history.stats(at: noon.addingTimeInterval(20 * 60))

        #expect(stats.uptimeDay == 0.95)
        #expect(stats.uptimeWeek == 0.95)
        #expect(stats.averageMilliseconds.map { Int($0) } == 109)
        #expect(stats.p95Milliseconds == 119)
        #expect(stats.bars.count == 48)
    }

    @Test func remembersWhenTheStateChanged() {
        var history = EndpointHistory()
        history.record(check(at: noon, status: 200, milliseconds: 90), isUp: true)
        history.record(check(at: noon.addingTimeInterval(60), status: 200, milliseconds: 90), isUp: true)
        history.record(check(at: noon.addingTimeInterval(120), status: 503, milliseconds: 90), isUp: false)

        let stats = history.stats(at: noon.addingTimeInterval(180))

        #expect(stats.isUp == false)
        #expect(stats.since == noon.addingTimeInterval(120))
    }

    @Test func dropsBucketsOlderThanAWeek() {
        var history = EndpointHistory()
        history.record(check(at: noon, status: 200, milliseconds: 90), isUp: true)
        history.record(check(at: noon.addingTimeInterval(8 * 86400), status: 200, milliseconds: 90), isUp: true)

        #expect(history.buckets.count == 1)
    }

    @Test func aDownHalfHourIsMarkedAndAnEmptyOneHasNoHeight() throws {
        var history = EndpointHistory()
        history.record(check(at: noon, status: nil, milliseconds: nil), isUp: false)
        let now = noon.addingTimeInterval(1800 * 3)

        let bars = history.stats(at: now).bars

        let down = try #require(bars.first { $0.isDown })
        #expect(down.milliseconds == nil)
        #expect(bars.last?.milliseconds == nil)
        #expect(bars.last?.isDown == false)
    }
}

@MainActor
struct ActivityStoreWidgetTests {
    private func store(probe: @escaping @Sendable (Endpoint) async -> EndpointCheck?) -> ActivityStore {
        ActivityStore(
            store: SnapshotStore(
                directory: FileManager.default.temporaryDirectory
                    .appending(path: "gw-activity-\(UUID().uuidString)")
            ),
            probe: probe
        )
    }

    private let endpoint = Endpoint(url: URL(string: "https://example.com/health")!)

    @Test func offlineKeepsThePreviousResultsAndDoesNotMarkTheEndpointDown() async {
        let answers = Mutex<[EndpointCheck?]>([
            EndpointCheck(date: Date(timeIntervalSince1970: 1_800_000_000), status: 200, milliseconds: 80),
            nil,
        ])
        let activity = store { _ in answers.withLock { $0.removeFirst() } }

        await activity.check([endpoint], at: Date(timeIntervalSince1970: 1_800_000_000), force: true)
        await activity.check([endpoint], at: Date(timeIntervalSince1970: 1_800_000_100), force: true)

        #expect(activity.endpointsOffline)
        #expect(activity.endpointChecks[endpoint.id]?.count == 1)
        #expect(activity.endpointChecks[endpoint.id]?.last?.isUp(expected: 200) == true)
        #expect(activity.endpointHistory[endpoint.id]?.lastWasUp == true)
    }

    @Test func aFailedRequestWhileOnlineIsDown() async {
        let activity = store { _ in EndpointCheck(date: Date(), status: nil, milliseconds: nil) }

        await activity.check([endpoint], force: true)

        #expect(!activity.endpointsOffline)
        #expect(activity.endpointChecks[endpoint.id]?.last?.isUp(expected: 200) == false)
    }

    @Test func aForcedCheckIgnoresTheInterval() async {
        let count = Mutex(0)
        let activity = store { _ in
            count.withLock { $0 += 1 }
            return EndpointCheck(date: Date(), status: 200, milliseconds: 10)
        }

        await activity.check([endpoint])
        await activity.check([endpoint])
        await activity.check([endpoint], force: true)

        #expect(count.withLock { $0 } == 2)
    }

    @Test func historySurvivesARestart() async {
        let folder = FileManager.default.temporaryDirectory.appending(path: "gw-activity-\(UUID().uuidString)")
        let first = ActivityStore(store: SnapshotStore(directory: folder), probe: { _ in
            EndpointCheck(date: Date(), status: 200, milliseconds: 10)
        })
        await first.check([endpoint], force: true)

        let second = ActivityStore(store: SnapshotStore(directory: folder))

        #expect(second.endpointHistory[endpoint.id]?.buckets.count == 1)
    }

    @Test func aCommandShowsAsRunningAndCanBeStopped() async throws {
        let activity = store { _ in nil }
        let command = UserCommand(name: "Wait", command: "sleep 30")

        let run = Task { await activity.run(command) }
        for _ in 0 ..< 200 where activity.runStarts[command.id] == nil || !activity.stop(command.id) {
            try await Task.sleep(for: .milliseconds(50))
        }
        await run.value

        #expect(activity.runStarts[command.id] == nil)
        #expect(activity.commandResults[command.id]?.wasStopped == true)
    }

    @Test func stopDoesNothingForACommandThatIsNotRunning() {
        let activity = store { _ in nil }

        #expect(!activity.stop(UUID()))
    }
}

struct CommandOutputTests {
    @Test func keepsTheEndOfALongOutputFromALineStart() {
        let lines = (1 ... 2000).map { "line \($0)" }.joined(separator: "\n")

        let kept = CommandResult.capped(lines)

        #expect(kept.count <= CommandResult.outputLimit)
        #expect(kept.hasSuffix("line 2000"))
        #expect(kept.hasPrefix("line "))
        #expect(!kept.hasPrefix("line 1\n"))
    }

    @Test func aShortOutputIsKeptWhole() {
        #expect(CommandResult.capped("a\nb") == "a\nb")
    }

    @Test func aResultSavedBeforeOutputWasKeptStillDecodes() throws {
        let json = #"{"status":1,"duration":2,"tail":"x","finishedAt":"2026-01-01T00:00:00Z"}"#
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let result = try decoder.decode(CommandResult.self, from: Data(json.utf8))

        #expect(result.output == nil)
        #expect(result.wasStopped == nil)
    }

    @Test func theRunnerKeepsTheOutput() async {
        struct Runner: ProcessRunning {
            func run(_: String, arguments _: [String], timeout _: TimeInterval) async throws -> ProcessOutput {
                ProcessOutput(status: 1, stdout: "a\nb\nc\nd\ne\nf", stderr: "")
            }
        }

        let result = await CommandRunner.run(UserCommand(name: "x", command: "y"), using: Runner())

        #expect(result.output == "a\nb\nc\nd\ne\nf")
        #expect(result.tail == "c\nd\ne\nf")
    }

    @Test func theTerminalScriptChangesFolderThenRunsTheCommand() {
        var command = UserCommand(name: "x", command: "make test")
        command.directory = "/tmp/it's here"

        let script = CommandRunner.terminalScript(for: command)

        #expect(script.contains(#"cd '/tmp/it'\''s here' || exit 1"#))
        #expect(script.contains("\nmake test\n"))
    }
}

struct DeveloperWidgetActionTests {
    @Test func newActionsSurviveTheIntentParameter() {
        let id = UUID()
        let actions: [WidgetCommand.Action] = [
            .stopCommand(id), .copyCommandOutput(id), .showCommandOutput(id), .openCommandInTerminal(id),
            .checkEndpoints, .refreshDocker,
            .selectGitRepository(path: "/tmp/site"), .copyDevServer(id: "1:3000"), .revealDevServer(id: "1:3000"),
        ]

        for action in actions {
            #expect(WidgetCommand.Action(encoded: action.encoded) == action)
        }
    }

    @Test func composeProjectIsReadFromTheLabels() {
        let labels = "com.docker.compose.config-hash=abc,com.docker.compose.project=shop,com.docker.compose.service=db"

        #expect(DockerParser.composeProject(labels) == "shop")
        #expect(DockerParser.composeProject("a=b") == nil)
        #expect(DockerParser.composeProject(nil) == nil)
        #expect(DockerParser.composeProject("com.docker.compose.project=") == nil)
    }

    @Test func containersCarryTheirComposeProject() {
        let line = #"{"ID":"a1","Names":"db","Image":"postgres:16","State":"running","Status":"Up 3 hours","#
            + #""Ports":"","Labels":"com.docker.compose.project=shop"}"#
        let alone = #"{"ID":"b2","Names":"solo","Image":"redis","State":"running","Status":"Up","Ports":""}"#

        let containers = DockerParser.containers(line + "\n" + alone)

        #expect(containers.map(\.project) == ["shop", nil])
    }
}
