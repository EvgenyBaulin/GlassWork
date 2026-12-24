import Foundation

extension SystemMonitor {
    func addDeveloperCatalog(to data: inout WidgetInstanceData, for kinds: Set<WidgetKind>) {
        if kinds.contains(.git) { data.repositories = developer.rawGit?.repositories }
        if kinds.contains(.containers) {
            data.containers = developer.rawDocker?.containers
            data.containerStatus = developer.options.dockerDisplay.containerStatus.rawValue
        }
        if kinds.contains(.devServers) { data.servers = developer.rawDevServers?.servers }
        if !kinds.isDisjoint(with: [.github, .githubReviews, .githubActions]) {
            data.github = activity.rawGitHub
            data.reviews = activity.rawReviews
            data.runs = activity.rawRuns
        }
        data.simulators = simulators.rawDevices
    }
}
