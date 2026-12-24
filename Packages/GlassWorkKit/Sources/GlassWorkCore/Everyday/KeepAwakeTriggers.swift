import Foundation

/// A condition that keeps the Mac awake by itself while it holds. Each one has its own switch, off by default.
public enum KeepAwakeTrigger: String, CaseIterable, Sendable {
    case apps, power, agents, building, downloads, schedule

    /// The switch in the module's options.
    public var optionKey: String {
        switch self {
        case .schedule: "whileScheduled"
        case .apps: ItemOption.keepAwakeWhileApps
        case .power: ItemOption.keepAwakeOnPower
        case .agents: ItemOption.keepAwakeWhileAgents
        case .building: ItemOption.keepAwakeWhileBuilding
        case .downloads: ItemOption.keepAwakeWhileDownloading
        }
    }
}

/// Why Keep Awake is on by itself.
public enum KeepAwakeReason: Sendable, Equatable {
    /// The name of the first chosen app that is running.
    case app(String)
    case building
    case agents
    case downloading
    case scheduled
    case power
}

/// What is true on the Mac now, as far as the triggers care. Only what a switched-on trigger needs is read.
public struct KeepAwakeConditions: Sendable, Equatable {
    /// Running apps, by bundle identifier, with the names they show.
    public var runningApps: [String: String]
    public var isOnPower: Bool
    public var isAgentRunning: Bool
    public var isBuilding: Bool
    public var isDownloading: Bool
    public var isScheduled = false
    /// The battery as read with the rest, so the floor is checked even when nothing else reads it. Nil on a Mac
    /// without one.
    public var battery: BatterySample?

    public init(
        runningApps: [String: String] = [:],
        isOnPower: Bool = false,
        isAgentRunning: Bool = false,
        isBuilding: Bool = false,
        isDownloading: Bool = false,
        battery: BatterySample? = nil
    ) {
        self.runningApps = runningApps
        self.isOnPower = isOnPower
        self.isAgentRunning = isAgentRunning
        self.isBuilding = isBuilding
        self.isDownloading = isDownloading
        self.battery = battery
    }

    /// A Mac without a battery is always on power.
    public static func isOnPower(_ battery: BatterySample?) -> Bool {
        battery?.isOnAC ?? true
    }
}

/// Which triggers are switched on, and the apps the first one waits for.
public struct KeepAwakeTriggers: Sendable, Equatable {
    public var enabled: Set<KeepAwakeTrigger>
    /// Bundle identifiers in the order they were added.
    public var apps: [String]
    public var schedule = KeepAwakeSchedule()
    /// Command-line AI tools that do not count.
    public var ignoredAgents: Set<String> = []
    /// Groups of build tools that do not count.
    public var ignoredBuildTools: Set<BuildToolGroup> = []
    /// Folders watched for downloads; empty means the Downloads folder.
    public var downloadFolders: [String] = []

    public init(enabled: Set<KeepAwakeTrigger> = [], apps: [String] = []) {
        self.enabled = enabled
        self.apps = apps
    }

    public init(options: [String: String]) {
        enabled = Set(KeepAwakeTrigger.allCases.filter { options.flag($0.optionKey, default: false) })
        apps = Self.apps(from: options[ItemOption.keepAwakeApps])
        schedule = KeepAwakeSchedule(options: options)
        ignoredAgents = Set(Self.apps(from: options["ignoredAgents"]))
        ignoredBuildTools = Set(Self.apps(from: options["ignoredBuildTools"]).compactMap(BuildToolGroup.init))
        downloadFolders = Self.folders(from: options["downloadFolders"])
    }

    /// A path may hold a comma, so folders are stored one per line.
    public static func folders(from text: String?) -> [String] {
        (text ?? "").split(separator: "\n").map(String.init)
    }

    /// Nothing to watch: no switch on, only the apps switch with no app chosen, or a schedule with no day.
    public var isEmpty: Bool {
        var active = enabled
        if apps.isEmpty { active.remove(.apps) }
        if schedule.days.isEmpty { active.remove(.schedule) }
        return active.isEmpty
    }

    /// The first condition that holds, most specific first, or nil when none does.
    public func holding(_ conditions: KeepAwakeConditions) -> KeepAwakeReason? {
        if enabled.contains(.apps), let name = apps.lazy.compactMap({ conditions.runningApps[$0] }).first {
            return .app(name)
        }
        if enabled.contains(.building), conditions.isBuilding {
            return .building
        }
        if enabled.contains(.agents), conditions.isAgentRunning {
            return .agents
        }
        if enabled.contains(.downloads), conditions.isDownloading {
            return .downloading
        }
        if enabled.contains(.schedule), conditions.isScheduled {
            return .scheduled
        }
        if enabled.contains(.power), conditions.isOnPower {
            return .power
        }
        return nil
    }

    public static func apps(from text: String?) -> [String] {
        var seen = Set<String>()
        return (text ?? "")
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    /// The stored value for a list of apps; nil for none, so an empty list is never stored.
    public static func stored(_ list: [String]) -> String? {
        let list = Self.apps(from: list.joined(separator: ","))
        return list.isEmpty ? nil : list.joined(separator: ",")
    }
}

/// Whether Keep Awake should be on, and why.
public struct KeepAwakeOutcome: Sendable, Equatable {
    public var isOn: Bool
    /// Nil while it is off, or on because the user turned it on.
    public var reason: KeepAwakeReason?

    public static let off = KeepAwakeOutcome(isOn: false, reason: nil)

    public init(isOn: Bool, reason: KeepAwakeReason?) {
        self.isOn = isOn
        self.reason = reason
    }
}

/// The rule that joins the user's switch with the triggers.
///
/// Keep Awake is on when the user turned it on or a trigger holds. Turning it off by hand while a trigger holds
/// keeps it off until no trigger holds, once; after that the triggers work again. A low battery turns it off
/// whatever the reason.
public struct KeepAwakeAutomation: Sendable, Equatable {
    /// The user turned it off while a trigger held, and no moment without one has come since.
    public private(set) var isHeldOff: Bool

    public init(isHeldOff: Bool = false) {
        self.isHeldOff = isHeldOff
    }

    public mutating func decide(
        triggers: KeepAwakeTriggers,
        conditions: KeepAwakeConditions,
        isManualOn: Bool,
        isBatteryLow: Bool
    ) -> KeepAwakeOutcome {
        let holding = triggers.holding(conditions)
        if holding == nil {
            isHeldOff = false
        }
        if isBatteryLow {
            return .off
        }
        if isManualOn {
            return KeepAwakeOutcome(isOn: true, reason: nil)
        }
        guard let holding, !isHeldOff else { return .off }
        return KeepAwakeOutcome(isOn: true, reason: holding)
    }

    /// Called when the user turns Keep Awake off.
    public mutating func turnedOffByHand(triggers: KeepAwakeTriggers, conditions: KeepAwakeConditions) {
        if triggers.holding(conditions) != nil {
            isHeldOff = true
        }
    }
}

/// Compilers start and end between files, so a scan can fall between two of them. Something seen in this scan or
/// the one before counts as still there.
public struct RecentSighting: Sendable, Equatable {
    private var previous = false

    public init() {}

    public mutating func update(_ isSeen: Bool) -> Bool {
        defer { previous = isSeen }
        return isSeen || previous
    }
}

/// Whether a browser is writing a file into the Downloads folder now. A partial file left behind by a browser that
/// quit stops growing, so only one changed within the last minute counts.
public enum DownloadsFolder {
    static let freshness: TimeInterval = 60

    /// - Parameter files: Names with the time each was last written.
    public static func isDownloading(_ files: [(name: String, modified: Date?)], at date: Date) -> Bool {
        files.contains { file in
            guard DockFiles.isPartial(name: file.name), let modified = file.modified else { return false }
            return date.timeIntervalSince(modified) < freshness
        }
    }

    static func isDownloading(in folder: URL, at date: Date) -> Bool {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))) ?? []
        // Only partial files are looked at closer, so a large folder costs one listing.
        let partial = names.filter { DockFiles.isPartial(name: $0) }.map { name in
            (name, lastWrite(folder.appending(path: name)))
        }
        return isDownloading(partial, at: date)
    }

    /// Safari downloads into a package, whose own date moves only when a file is added to it.
    private static func lastWrite(_ url: URL) -> Date? {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .isDirectoryKey]
        let values = try? url.resourceValues(forKeys: keys)
        guard values?.isDirectory == true else { return values?.contentModificationDate }
        let inside = (try? FileManager.default.contentsOfDirectory(
            at: url, includingPropertiesForKeys: [.contentModificationDateKey]
        )) ?? []
        let dates = inside
            .compactMap { try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }
        return ([values?.contentModificationDate].compactMap(\.self) + dates).max()
    }
}
