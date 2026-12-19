import AppKit

/// Looks at what the switched-on triggers of Keep Awake need, every few seconds, and hands it to the store.
///
/// Nothing runs while no trigger is on. The process list is read in this process, off the main thread, and command
/// lines only for the few names that need them. While the screen is off or locked the watcher rests, except when a
/// trigger holds Keep Awake on: it still looks, more slowly, so the Mac can sleep once the build or the agent ends.
@MainActor
public final class KeepAwakeWatcher {
    static let interval = Duration.seconds(8)
    static let pausedInterval = Duration.seconds(30)

    private let everyday: EverydayStore
    private var triggers = KeepAwakeTriggers()
    private var isPaused = false
    private var task: Task<Void, Never>?
    private var building = RecentSighting()
    private var agents = RecentSighting()

    public init(everyday: EverydayStore) {
        self.everyday = everyday
        triggers = everyday.keepAwakeRule.triggers
        everyday.onKeepAwakeTriggersChange = { [weak self] in self?.apply($0) }
    }

    public func apply(_ triggers: KeepAwakeTriggers) {
        guard triggers != self.triggers else { return }
        self.triggers = triggers
        restart()
    }

    public func setPaused(_ paused: Bool) {
        guard paused != isPaused else { return }
        isPaused = paused
        restart()
    }

    private func restart() {
        task?.cancel()
        task = nil
        building = RecentSighting()
        agents = RecentSighting()
        guard !triggers.isEmpty else {
            everyday.updateKeepAwakeConditions(KeepAwakeConditions())
            return
        }
        task = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                if !isPaused || everyday.keepAwakeReason != nil {
                    await scan()
                }
                try? await Task.sleep(for: isPaused ? Self.pausedInterval : Self.interval)
            }
        }
    }

    private func scan() async {
        let enabled = triggers.enabled
        let processes = await Task.detached(priority: .utility) {
            ProcessScan.read(
                agents: enabled.contains(.agents),
                building: enabled.contains(.building),
                downloads: enabled.contains(.downloads)
            )
        }.value
        guard !Task.isCancelled else { return }
        var conditions = KeepAwakeConditions(battery: processes.battery)
        conditions.isOnPower = KeepAwakeConditions.isOnPower(processes.battery)
        conditions.isBuilding = building.update(processes.isBuilding)
        conditions.isAgentRunning = agents.update(processes.isAgentRunning)
        conditions.isDownloading = processes.isDownloading
        if enabled.contains(.apps) {
            conditions.runningApps = Self.runningApps(among: Set(triggers.apps))
        }
        everyday.updateKeepAwakeConditions(conditions)
    }

    private static func runningApps(among chosen: Set<String>) -> [String: String] {
        var found: [String: String] = [:]
        for app in NSWorkspace.shared.runningApplications {
            guard let id = app.bundleIdentifier, chosen.contains(id) else { continue }
            found[id] = app.localizedName ?? id
        }
        return found
    }
}

/// One look at the processes, the Downloads folder and the battery, made off the main thread.
private struct ProcessScan: Sendable {
    var isAgentRunning = false
    var isBuilding = false
    var isDownloading = false
    var battery: BatterySample?

    static func read(agents: Bool, building: Bool, downloads: Bool) -> ProcessScan {
        var scan = ProcessScan(battery: BatteryReader.sample())
        if downloads, let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first {
            scan.isDownloading = DownloadsFolder.isDownloading(in: folder, at: Date())
        }
        guard agents || building else { return scan }
        let commands = ProcessCommands.running { name in
            (agents && AIAgentProcesses.wantsWords(name)) || (building && BuildTools.wantsWords(name))
        }
        scan.isAgentRunning = agents && AIAgentProcesses.isRunning(commands)
        scan.isBuilding = building && BuildTools.isBuilding(commands)
        return scan
    }
}
