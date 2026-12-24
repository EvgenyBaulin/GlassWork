import AppKit
import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

@MainActor
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct DeveloperSettingsSnapshotTests {
    func settings(module: ModuleID, dark: Bool, russian: Bool) {
        AppLocalization.$override.withValue(russian ? .russian : .english) {
            var data = DataSamples.git
            data.docker = DataSamples.containers.docker
            data.devServers = DataSamples.devServers.devServers
            data.github = DataSamples.github.github
            data.instanceData = WidgetInstanceData()
            data.instanceData?.simulators = [SimulatorDevice(
                id: "phone",
                name: "iPhone",
                runtime: "iOS 26.1",
                isBooted: false
            )]
            let repositories = (data.git?.repositories ?? []).prefix(2).map(\.path).joined(separator: "\n")
            let view = DeveloperSettingsContent(module: module, values: .constant([
                "shownRepositories": repositories, "containerStatus": "stopped",
                "containerProjects": "website", "serverProjects": "website", "allowedPorts": "3000\n8080",
                "githubRepositories": "example/website", "favouriteDevices": "missing-device",
                "simulatorRuntimes": "iOS 26.1",
            ]), showsAdvanced: true, snapshot: data, store: Self.store())
                .padding(24).frame(width: 720).fixedSize(horizontal: false, vertical: true)
                .environment(\.locale, Locale(identifier: russian ? "ru_RU" : "en_US"))
            snapshotPanel(view, name: "\(module.rawValue)-\(russian ? "ru" : "en")", dark: dark, testName: "settings")
        }
    }

    /// Default settings in a file of their own, for the rows that read the store.
    private static func store() -> SettingsStore {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        return SettingsStore(file: SettingsFile(url: folder.appending(path: "settings.json")))
    }

    func widget(kind: WidgetKind, dark: Bool) {
        var snapshot: WidgetSnapshot
        var selection = WidgetInstanceSelection()
        switch kind {
        case .git:
            snapshot = DataSamples.git
            selection.repositoryIDs = snapshot.git?.repositories.suffix(1).map(\.path) ?? []
        case .containers:
            snapshot = DataSamples.containers
            selection.containerIDs = snapshot.docker?.containers.suffix(1).map(\.id) ?? []
        case .devServers:
            snapshot = DataSamples.devServers
            selection.serverPorts = snapshot.devServers?.servers.suffix(1).map { String($0.port) } ?? []
        default:
            snapshot = DataSamples.github
            selection.remoteRepositoryIDs = snapshot.github?.mine.suffix(1).map(\.repository) ?? []
        }
        widgetSnapshot(
            WidgetFace(kind: kind, size: .large, snapshot: selection.project(snapshot, at: sampleNow), now: sampleNow),
            size: .large, dark: dark, named: "\(kind.rawValue)-\(dark ? "dark" : "light")",
            testName: "configuredWidgets"
        )
    }

    @Test(arguments: [true, false])
    func simulatorFavourites(dark: Bool) {
        let devices = [
            SimulatorDevice(id: "phone", name: "iPhone", runtime: "iOS 26.1", isBooted: false),
            SimulatorDevice(id: "watch", name: "Watch", runtime: "watchOS 26", isBooted: false),
        ]
        let options = DeveloperDisplayOptions(options: ["favouriteDevices": "phone"])
        snapshotPanel(
            SimulatorsCard(state: .devices(options.simulators(devices))),
            name: "simulator-favourites",
            dark: dark
        )
    }

    @Test(arguments: [ModuleID.git, .docker, .devServers, .github, .simulators], [true, false])
    func englishSettings(module: ModuleID, dark: Bool) { settings(module: module, dark: dark, russian: false) }

    @Test(arguments: [WidgetKind.git, .containers, .devServers, .github], [true, false])
    func configuredWidgets(kind: WidgetKind, dark: Bool) { widget(kind: kind, dark: dark) }
}

@MainActor
@Suite(
    .serialized,
    .enabled(if: AppLocalization.available.contains("ru")),
    .enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil)
)
struct DeveloperSettingsRussianSnapshotTests {
    @Test(arguments: [ModuleID.git, .docker, .devServers, .github, .simulators], [true, false])
    func settings(module: ModuleID, dark: Bool) {
        DeveloperSettingsSnapshotTests().settings(module: module, dark: dark, russian: true)
    }
}
