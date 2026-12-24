import Foundation
@testable import GlassWorkCore
import Testing

struct DeveloperDisplayTests {
    private var running: DockerContainer {
        DockerContainer(id: "one", name: "Web", image: "web", status: "Up", isRunning: true, ports: [], project: "site")
    }

    private var stopped: DockerContainer {
        DockerContainer(
            id: "two",
            name: "DB",
            image: "db",
            status: "Exited",
            isRunning: false,
            ports: [],
            project: "data"
        )
    }

    @Test func oldSettingsAndDefaults() throws {
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
        let options = DeveloperOptions(settings: settings)
        #expect(options.dockerDisplay.containerStatus == .all)
        #expect(options.gitDisplay.repositories.isEmpty)
        #expect(DeveloperDisplayOptions(options: ["containerStatus": "future"]).containerStatus == .all)
        let snapshot = try JSONDecoder().decode(
            WidgetSnapshot.self,
            from: JSONEncoder().encode(WidgetSnapshot(date: .now))
        )
        #expect(snapshot.instanceData == nil)
    }

    @Test func containersIntersectStatusProjectAndIdentity() {
        let reading = DockerReading.containers([running, stopped], context: "local")
        #expect(DeveloperDisplayOptions().docker(reading) == reading)
        #expect(DeveloperDisplayOptions(options: ["containerStatus": "stopped"]).docker(reading)
            .containers == [stopped])
        #expect(DeveloperDisplayOptions(options: [
            "containerProjects": "site",
            "containerStatus": "running",
            "containerIDs": "two",
        ]).docker(reading).containers.isEmpty)
        #expect(DeveloperDisplayOptions().docker(.notRunning) == .notRunning)
    }

    @Test func repositoryOrderAndMissingSources() {
        let first = GitRepository(path: "/one"), second = GitRepository(path: "/two")
        let reading = GitReading.repositories([first, second])
        #expect(DeveloperDisplayOptions(options: ["shownRepositories": "/two\n/one\n/two"]).git(reading)
            .repositories == [
                second,
                first,
            ])
        #expect(DeveloperDisplayOptions(options: ["shownRepositories": "/gone"]).git(reading).repositories.isEmpty)
        var snapshot = WidgetSnapshot(date: .now)
        snapshot.git = reading
        var selection = WidgetInstanceSelection()
        selection.repositoryIDs = ["/gone"]
        #expect(selection.project(snapshot, at: .now).git == reading)
        selection.repositoryIDs = ["/two"]
        #expect(selection.project(snapshot, at: .now).git?.repositories == [second])
        #expect(snapshot.git == reading)
    }

    @Test func serversMatchProjectAndAllowedPort() {
        let first = DevServer(port: 3000, pid: 1, process: "node", project: "site", kind: .web)
        let second = DevServer(port: 5432, pid: 2, process: "db", project: "data", kind: .service)
        let reading = DevServerReading.servers([first, second])
        #expect(DeveloperDisplayOptions(options: ["allowedPorts": "3000\n70000"]).servers(reading).servers == [first])
        #expect(DeveloperDisplayOptions(options: ["serverProjects": "data"]).servers(reading).servers == [second])
        #expect(DeveloperDisplayOptions().servers(.failed) == .failed)
    }

    @Test func repositoryNamesMatchExactlyIgnoringCase() {
        let options = DeveloperDisplayOptions(options: ["githubRepositories": "Owner/Repo"])
        #expect(options.includes(repository: "owner/repo"))
        #expect(!options.includes(repository: "owner/repository"))
        #expect(!options.includes(repository: nil))
    }

    @Test func simulatorRuntimeAndFavouriteOrder() {
        let first = SimulatorDevice(id: "one", name: "Phone", runtime: "iOS 26.1", isBooted: true)
        let second = SimulatorDevice(id: "two", name: "Watch", runtime: "watchOS 26", isBooted: false)
        #expect(DeveloperDisplayOptions(options: ["simulatorRuntimes": "watchOS 26"])
            .simulators([first, second]) == [second])
        #expect(DeveloperDisplayOptions(options: ["favouriteDevices": "two\none"]).simulators([first, second]) == [
            second,
            first,
        ])
        #expect(DeveloperDisplayOptions(options: ["favouriteDevices": "gone"]).simulators([first]).isEmpty)
    }

    @Test func resetSaveReloadPreservesUnknownFields() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let file = SettingsFile(url: url)
        var settings = AppSettings()
        for module in [ModuleID.git, .docker, .devServers, .github, .simulators] {
            settings.update(module) { $0.options = [
                "future": "keep",
                "shownRepositories": "/old",
                "containerStatus": "stopped",
            ] }
        }
        try file.save(settings)
        var json = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        var modules = try #require(json["modules"] as? [[String: Any]])
        modules[0]["futureField"] = ["keep": true]
        json["modules"] = modules
        try JSONSerialization.data(withJSONObject: json).write(to: url)
        for module in [ModuleID.git, .docker, .devServers, .github, .simulators] {
            settings.update(module) { $0.options = DeveloperDisplayOptions.resetting($0.options) }
        }
        try file.save(settings)
        let reloaded = try file.load()
        let loaded = try #require(reloaded)
        #expect(loaded.module(.docker)?.options == ["future": "keep"])
        let saved = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        #expect((saved["modules"] as? [[String: Any]])?.first?["futureField"] != nil)
    }

    @Test func instanceFiltersUseCatalogAndKeepOtherInstancesIndependent() {
        let now = Date.now
        var snapshot = WidgetSnapshot(date: now)
        snapshot.docker = .containers([running], context: "local")
        snapshot.instanceData = WidgetInstanceData()
        snapshot.instanceData?.containers = [running, stopped]
        var first = WidgetInstanceSelection(), second = WidgetInstanceSelection()
        first.containerStatus = "stopped"
        second.containerIDs = ["one"]
        #expect(first.project(snapshot, at: now).docker?.containers == [stopped])
        #expect(second.project(snapshot, at: now).docker?.containers == [running])
        first.containerIDs = ["gone"]
        #expect(first.project(snapshot, at: now).docker == snapshot.docker)
        let firstServer = DevServer(port: 3000, pid: 1, process: "node", project: "one", kind: .web)
        let secondServer = DevServer(port: 8080, pid: 2, process: "node", project: "two", kind: .web)
        snapshot.devServers = .servers([firstServer])
        snapshot.instanceData?.servers = [firstServer, secondServer]
        first.serverPorts = ["8080"]
        #expect(first.project(snapshot, at: now).devServers?.servers == [secondServer])
        #expect(second.project(snapshot, at: now).devServers?.servers == [firstServer])
    }

    @Test func githubFiltersBothListsAndRuns() {
        let now = Date.now
        let first = PullRequestSummary(title: "One", repository: "owner/one", number: 1, url: "one", updatedAt: now)
        let second = PullRequestSummary(title: "Two", repository: "owner/two", number: 2, url: "two", updatedAt: now)
        let options = DeveloperDisplayOptions(options: ["githubRepositories": "OWNER/TWO"])
        let filtered = options.github(WidgetGitHub(requested: [first, second], mine: [first, second]))
        #expect(filtered.requested == [second])
        #expect(filtered.mine == [second])
        var snapshot = WidgetSnapshot(date: now)
        snapshot.github = filtered
        snapshot.instanceData = WidgetInstanceData()
        snapshot.instanceData?.github = WidgetGitHub(requested: [first, second], mine: [first, second])
        snapshot.runs = [.init(
            id: 1,
            name: "Build",
            branch: "main",
            state: .passed,
            createdAt: now,
            repository: "owner/two"
        )]
        var selection = WidgetInstanceSelection()
        selection.remoteRepositoryIDs = ["owner/one"]
        #expect(selection.project(snapshot, at: now).github?.mine == [first])
        #expect(selection.project(snapshot, at: now).runs.isEmpty)
    }
}
