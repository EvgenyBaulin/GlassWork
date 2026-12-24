import Foundation

/// Developer module choices, read from `ModuleSettings.options`.
public struct DeveloperOptions: Sendable, Equatable {
    public enum Key {
        public static let host = "host"
        public static let pingInterval = "intervalSeconds"
        public static let pingTimeout = "timeoutSeconds"
        public static let devServerPorts = "portRange"
        public static let devServerSeconds = "updateSeconds"
        public static let devServerIgnore = "ignore"
        public static let refreshMinutes = "refreshMinutes"
        public static let repository = "repository"
        public static let repositories = "repositories"
        public static let autoDiscover = "autoDiscover"
        public static let searchDepth = "searchDepth"
        /// Bundle identifier of the app that opens a dev server; missing means the default browser.
        public static let openIn = "openIn"
        public static let dockerPath = "dockerPath"
    }

    public var pingHost = PingHost.fallback
    public var pingIntervalSeconds = 30
    public var pingTimeoutSeconds = 2
    public var devServerSeconds = 30
    public var devServerRule = DevServerRule()
    /// The share of a limit that counts as nearly used up.
    public var usageWarnShare = AIUsageReading.alertShare
    public var aiRefreshMinutes = 5
    public var usagePresentation = AIUsagePresentation()
    /// Tools of the usage module switched off in Settings.
    public var aiDisabledTools: Set<AITool> = []
    /// The tool the widget leads with; nil is the first one found.
    public var aiWidgetTool: AITool?
    /// A folder picked by hand, searched when a tool is not in the home folder.
    public var aiSourceFolder: String?
    /// The repository shown in the menu bar.
    public var gitRepository: String?
    /// Repositories added by hand, on top of those found in `~/Developer`.
    public var gitRepositories: [String] = []
    /// The repository the Git widget was given, which is read along with the others.
    public var gitWidgetRepository: String?
    /// Off leaves only the repositories added by hand.
    public var gitAutoDiscover = true
    /// How many levels below `~/Developer` to look.
    public var gitSearchDepth = 2
    /// Bundle identifier of the browser that opens a dev server; nil is the default browser.
    public var devServerOpener: String?
    /// The docker binary picked by hand; nil looks in the usual folders.
    public var dockerPath: String?
    public var gitDisplay = DeveloperDisplayOptions()
    public var dockerDisplay = DeveloperDisplayOptions()
    public var devServersDisplay = DeveloperDisplayOptions()

    public init() {}

    public init(settings: AppSettings) {
        if let host = settings.module(.ping)?.options[Key.host], PingHost.isValid(host) {
            pingHost = host
        }
        let ping = settings.module(.ping)?.options ?? [:]
        pingIntervalSeconds = min(max(ping.number(Key.pingInterval, default: 30), 5), 600)
        pingTimeoutSeconds = min(max(ping.number(Key.pingTimeout, default: 2), 1), 10)
        gitDisplay = DeveloperDisplayOptions(options: settings.module(.git)?.options ?? [:])
        dockerDisplay = DeveloperDisplayOptions(options: settings.module(.docker)?.options ?? [:])
        devServersDisplay = DeveloperDisplayOptions(options: settings.module(.devServers)?.options ?? [:])
        let servers = settings.module(.devServers)?.options ?? [:]
        devServerSeconds = min(max(servers.number(Key.devServerSeconds, default: 30), 5), 600)
        devServerOpener = servers[Key.openIn].flatMap { $0.isEmpty ? nil : $0 }
        devServerRule = DevServerRule(range: servers[Key.devServerPorts], ignored: servers[Key.devServerIgnore])
        usagePresentation = AIUsagePresentation(options: settings.module(.aiUsage)?.options ?? [:])
        aiDisabledTools = AIUsageOption.disabledTools(settings.module(.aiUsage)?.options ?? [:])
        usageWarnShare = AIUsageOption.warnShare(settings.module(.aiUsage)?.options ?? [:])
        aiWidgetTool = AIUsageOption.chosenWidgetTool(settings.module(.aiUsage)?.options ?? [:])
        aiSourceFolder = AIUsageOption.chosenSourceFolder(settings.module(.aiUsage)?.options ?? [:])
        if let minutes = settings.module(.aiUsage)?.options[Key.refreshMinutes].flatMap({ Int($0) }),
           (1 ... 1440).contains(minutes)
        {
            aiRefreshMinutes = minutes
        }
        dockerPath = settings.module(.docker)?.options[Key.dockerPath].flatMap { $0.isEmpty ? nil : $0 }
        let git = settings.module(.git)?.options
        gitRepository = git?[Key.repository]
        gitRepositories = Self.decode(git?[Key.repositories])
        gitWidgetRepository = settings.widgets.git.ownRepository
        gitAutoDiscover = git?.flag(Key.autoDiscover, default: true) ?? true
        gitSearchDepth = git?.number(Key.searchDepth, default: 2) == 1 ? 1 : 2
    }

    /// Options are plain strings, so a list is stored one path per line.
    public static func encode(_ paths: [String]) -> String? {
        paths.isEmpty ? nil : paths.joined(separator: "\n")
    }

    public static func decode(_ text: String?) -> [String] {
        text?.split(whereSeparator: \.isNewline).map(String.init) ?? []
    }
}

public extension ModuleID {
    /// Modules read by `DeveloperStore`.
    static let developerCollected: Set<ModuleID> = [.aiUsage, .git, .devServers, .docker, .ping, .vpn, .wifi]
}

public extension AppSettings {
    /// A module in the Hub only reads while a panel or the Hub is open, so Ping stays silent the rest of the time.
    func developerDemand(panelOpen: Bool) -> Set<ModuleID> {
        Set(modules.filter { setting in
            ModuleID.developerCollected.contains(setting.id)
                && (setting.mode == .menuBar || (panelOpen && setting.mode == .hubOnly))
        }.map(\.id))
    }
}
