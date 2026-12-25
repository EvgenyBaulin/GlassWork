import Foundation
@testable import GlassWorkCore
import Testing

@MainActor
struct DockerInventoryTests {
    @Test func readsUniqueImagesAndVolumes() throws {
        let images = try DockerParser.images(textFixture("docker-images.jsonl"))
        let volumes = try DockerParser.volumes(textFixture("docker-volumes.jsonl"))
        #expect(images.map(\.repository) == ["lantern/api", "lantern/cache", "<none>"])
        #expect(volumes.map(\.name) == ["lantern_data", "meadow_cache"])
        let inventory = DockerInventory(images: images, volumes: volumes)
        #expect(inventory.totalImageBytes == 1_500_500_000)
    }

    @Test func skipsMalformedLinesAndPreservesUnknownSizes() {
        let text = #"{"ID":"odd","Repository":"meadow/worker","Tag":"dev","Size":"unknown"}"#
        let images = DockerParser.images("invalid\n{}\n\(text)")
        #expect(images.count == 1)
        #expect(DockerInventory(images: images, volumes: []).totalImageBytes == nil)
        #expect(DockerParser.volumes("invalid\n{}").isEmpty)
        #expect(DockerInventory(images: [], volumes: []).totalImageBytes == 0)
    }

    @Test(arguments: [
        ("Up 3 hours", "Up 3 h"), ("Up About a minute", "Up 1 min"), ("Up 45 seconds (healthy)", "Up 45 s (healthy)"),
        ("Exited (0) 2 days ago", "Exited (0) 2 days ago"), ("Up 5 minutes", "Up 5 min"),
    ])
    func shortStatus(status: String, expected: String) {
        let container = DockerContainer(id: "1", name: "db", image: "db:1", status: status, isRunning: true, ports: [])
        #expect(container.shortStatus == expected)
    }

    @Test(arguments: [("12B", Int64(12)), ("2.5kB", 2500), ("0B", 0), ("1TB", 1_000_000_000_000)])
    func decimalSizes(text: String, bytes: Int64) {
        #expect(DockerParser.imageBytes(text) == bytes)
    }

    @Test(arguments: ["", "-1GB", "infGB", "1XB", "99999999999999PB"])
    func rejectsBadSizes(text: String) {
        #expect(DockerParser.imageBytes(text) == nil)
    }

    @Test func inventoryUsesTheRunnerAndKeepsPartialFailuresUnknown() async throws {
        let volumes = try textFixture("docker-volumes.jsonl")
        let runner = FakeRunner { _, arguments in
            ProcessOutput(status: arguments.first == "image" ? 1 : 0, stdout: volumes, stderr: "")
        }
        let inventory = await DockerCollector(runner: runner, locate: { "/mock/docker" }).inventory()
        #expect(inventory?.images == nil)
        #expect(inventory?.volumes?.count == 2)
        #expect(runner.calls == [
            ["/mock/docker", "image", "ls", "--format", "json"],
            ["/mock/docker", "volume", "ls", "--format", "json"],
        ])
    }

    @Test func missingOrUnavailableDockerHasNoInventory() async {
        let runner = FakeRunner { _, _ in ProcessOutput(status: 1, stdout: "", stderr: "Unavailable") }
        #expect(await DockerCollector(runner: runner, locate: { nil }).inventory() == nil)
        #expect(runner.calls.isEmpty)
        #expect(await DockerCollector(runner: runner, locate: { "/mock/docker" }).inventory() == nil)
    }

    @Test func storeReadsInventoryAtTheSlowPaceAndRetryBypassesIt() async throws {
        let images = try textFixture("docker-images.jsonl")
        let volumes = try textFixture("docker-volumes.jsonl")
        let runner = FakeRunner { _, arguments in
            let text = arguments.first == "image" ? images : arguments.first == "volume" ? volumes : ""
            return ProcessOutput(status: 0, stdout: text, stderr: "")
        }
        let store = DeveloperStore(runner: runner)
        store.options.dockerPath = "/bin/echo"
        let now = Date()
        await store.refreshDocker()
        #expect(!store.isUpdating(.docker))
        #expect(store.dockerInventory?.images?.count == 3)
        let count = runner.calls.count
        store.tick(at: now.addingTimeInterval(1), demand: [.docker])
        #expect(runner.calls.count == count)
        await store.refreshDocker()
        #expect(runner.calls.count == 2 * count)
        #expect(WidgetCommand.Action(encoded: WidgetCommand.Action.refreshDocker.encoded) == .refreshDocker)
        #expect(WidgetCommand.Action.refreshDocker.affectedKinds == [.containers])
    }

    @Test func retryWaitsForInventoryAlreadyInFlight() async {
        let gate = AsyncStream<Void>.makeStream()
        let runner = InventoryGateRunner(gate: gate.stream)
        let store = DeveloperStore(runner: runner)
        store.options.dockerPath = "/bin/echo"
        store.refresh(.docker)
        while await !runner.waiting { await Task.yield() }
        var retryStarted = false
        var finished = false
        let retry = Task {
            retryStarted = true
            await store.refreshDocker()
            finished = true
        }
        while !retryStarted { await Task.yield() }
        #expect(!finished)
        #expect(store.isUpdating(.docker))
        gate.continuation.finish()
        await retry.value
        #expect(finished)
        #expect(!store.isUpdating(.docker))
        #expect(store.dockerInventory?.volumes == [])
        #expect(await runner.volumeReads == 1)
    }
}

private actor InventoryGateRunner: ProcessRunning {
    let gate: AsyncStream<Void>
    private(set) var waiting = false
    private(set) var volumeReads = 0

    init(gate: AsyncStream<Void>) {
        self.gate = gate
    }

    func run(_: String, arguments: [String], timeout _: TimeInterval) async throws -> ProcessOutput {
        if arguments.first == "volume" {
            volumeReads += 1
            waiting = true
            for await _ in gate {}
        }
        return ProcessOutput(status: 0, stdout: "", stderr: "")
    }
}
