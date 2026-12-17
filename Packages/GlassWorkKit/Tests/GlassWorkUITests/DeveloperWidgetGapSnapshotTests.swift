import AppKit
@testable import GlassWorkCore
@testable import GlassWorkUI
import SnapshotTesting
import SwiftUI
import Testing

/// Endpoints, Commands, Containers (Compose and Retry), Git selection and Dev Servers actions.
/// Pixel snapshots run locally only.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct DeveloperWidgetGapSnapshotTests {
    private func render(
        _ kind: WidgetKind,
        _ snapshot: WidgetSnapshot,
        _ name: String,
        sizes: [WidgetSize],
        file: StaticString = #filePath,
        testName: String = #function,
        line: UInt = #line
    ) {
        for size in sizes {
            for dark in [true, false] {
                widgetSnapshot(
                    WidgetFace(kind: kind, size: size, snapshot: snapshot, now: sampleNow),
                    size: size,
                    dark: dark,
                    named: "\(kind.rawValue)-\(name)-\(size.rawValue)-\(dark ? "dark" : "light")",
                    file: file,
                    testName: testName,
                    line: line
                )
            }
        }
    }

    // MARK: Endpoints

    private static let hosts = [
        "https://status.example.test", "https://api.example.test/health", "https://example.test",
        "https://docs.example.test", "http://localhost:3000/api",
    ]

    private static func endpoints(down: Bool, paused: Bool = false) -> WidgetSnapshot {
        var snapshot = WidgetSnapshot(date: sampleNow)
        snapshot.endpoints = hosts.map { Endpoint(url: URL(string: $0)!) }
        for (index, endpoint) in snapshot.endpoints.enumerated() {
            let isDown = down && index == 0
            snapshot.endpointChecks[endpoint.id] = (0 ..< 12).map { step in
                let wave = 90 + 60 * abs(sin(Double(step + index)))
                let failing = isDown && step >= 8
                return EndpointCheck(
                    date: sampleNow.addingTimeInterval(Double(step - 12) * 60),
                    status: failing ? 503 : 200,
                    milliseconds: failing ? nil : wave
                )
            }
            var stats = EndpointStats()
            stats.isUp = !isDown
            stats.since = sampleNow.addingTimeInterval(isDown ? -2160 : -(index == 3 ? 6 * 86400 : 5400))
            stats.uptimeDay = isDown ? 0.979 : 1
            stats.uptimeWeek = 0.996
            stats.averageMilliseconds = 182
            stats.p95Milliseconds = 410
            stats.bars = (0 ..< 48).map { slot in
                let slow = slot % 11 == 4
                return EndpointStats.Bar(
                    milliseconds: 60 + 120 * abs(sin(Double(slot + index))),
                    isDown: isDown && slot >= 44,
                    isSlow: slow
                )
            }
            snapshot.endpointStats = (snapshot.endpointStats ?? [:]).merging([endpoint.id: stats]) { $1 }
        }
        snapshot.endpointsOffline = paused
        return snapshot
    }

    @Test func endpointsOneDown() {
        let snapshot = Self.endpoints(down: true)
        render(.endpoints, snapshot, "down", sizes: [.small, .medium, .large, .extraLarge])
    }

    @Test func endpointsAllUp() {
        render(.endpoints, Self.endpoints(down: false), "up", sizes: [.medium])
    }

    @Test func endpointsOfflineKeepPreviousResults() {
        render(.endpoints, Self.endpoints(down: false, paused: true), "offline", sizes: [.small, .medium])
    }

    @Test func endpointsEmpty() {
        render(.endpoints, WidgetSnapshot(date: sampleNow), "empty", sizes: [.small, .medium])
    }

    // MARK: Commands

    private static func commands(running: Bool, failed: Bool = true) -> WidgetSnapshot {
        var snapshot = WidgetSnapshot(date: sampleNow)
        var build = UserCommand(name: "Build", command: "make build")
        build.directory = "~/Developer/site"
        let tests = UserCommand(name: "Run tests", command: "make test")
        let deploy = UserCommand(name: "Deploy", command: "make deploy")
        var prod = UserCommand(name: "Deploy prod", command: "make prod")
        prod.asksFirst = true
        snapshot.commands = [build, tests, deploy, prod]
        snapshot.commandResults[build.id] = CommandResult(
            status: 0, duration: 42, tail: "Build succeeded", finishedAt: sampleNow,
            output: "Compiling\nBuild succeeded"
        )
        if failed {
            let output = (1 ... 10).map { "step \($0) ok" }.joined(separator: "\n") + "\nerror: 2 tests failed"
            snapshot.commandResults[tests.id] = CommandResult(
                status: 1, duration: 8, tail: "step 10 ok\nerror: 2 tests failed",
                finishedAt: sampleNow.addingTimeInterval(1), output: output
            )
        }
        snapshot.commandResults[deploy.id] = CommandResult(
            status: 143, duration: 5, tail: "", finishedAt: sampleNow.addingTimeInterval(-60), wasStopped: true
        )
        if running {
            snapshot.commandRuns = [deploy.id: sampleNow.addingTimeInterval(-75)]
        }
        return snapshot
    }

    @Test func commandsFinished() {
        render(.commands, Self.commands(running: false), "finished", sizes: [.small, .medium, .large, .extraLarge])
    }

    @Test func commandsRunning() {
        let snapshot = Self.commands(running: true, failed: false)
        for size in [WidgetSize.medium, .extraLarge] {
            for dark in [true, false] {
                widgetSnapshot(
                    CommandsWidget(size: size, snapshot: snapshot, fixedNow: sampleNow),
                    size: size,
                    dark: dark,
                    named: "commands-running-\(size.rawValue)-\(dark ? "dark" : "light")"
                )
            }
        }
    }

    @Test func commandsEmpty() {
        render(.commands, WidgetSnapshot(date: sampleNow), "empty", sizes: [.medium])
    }

    // MARK: Containers

    @Test func containersGroupedByComposeProject() {
        var snapshot = DataSamples.containers
        guard case let .containers(list, context) = snapshot.docker else { return }
        let grouped = list.map { container in
            ["1", "2", "3"].contains(container.id)
                ? DockerContainer(
                    id: container.id, name: container.name, image: container.image, status: container.status,
                    isRunning: container.isRunning, ports: container.ports, project: "pocket-api"
                )
                : container
        }
        snapshot.docker = .containers(grouped, context: context)
        snapshot.dockerInventory = DockerInventory(
            images: DockerParser.images(
                #"{"ID":"lantern","Repository":"lantern/api","Tag":"dev","Size":"1.25GB"}"#
            ),
            volumes: DockerParser.volumes(#"{"Name":"lantern_data","Driver":"local"}"#)
        )
        render(.containers, snapshot, "compose", sizes: [.large, .extraLarge])
    }

    @Test func containersRetryWhenDockerIsNotRunning() {
        var snapshot = WidgetSnapshot(date: sampleNow)
        snapshot.docker = .notRunning
        render(.containers, snapshot, "retry", sizes: [.medium])
    }

    // MARK: Git and Dev Servers

    @Test func gitShowsTheSelectedRepository() {
        var snapshot = DataSamples.git
        snapshot.gitSelected = snapshot.git?.repositories[3].path
        render(.git, snapshot, "selected", sizes: [.extraLarge])
    }

    @Test func devServerDetailsCanCopyAndReveal() {
        var snapshot = DataSamples.devServers
        snapshot.devServers = .servers(snapshot.devServers?.servers.map {
            DevServer(
                port: $0.port, pid: $0.pid, process: $0.process, tool: $0.tool, project: $0.project, kind: $0.kind,
                uptime: $0.uptime, directory: "/tmp/\($0.project)"
            )
        } ?? [])
        render(.devServers, snapshot, "actions", sizes: [.extraLarge])
    }
}
