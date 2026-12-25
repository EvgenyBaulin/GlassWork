import Foundation

public extension WidgetKind {
    /// The Screen Time log feeds all of these.
    static let screenTimeKinds: Set<WidgetKind> = [
        .screenTime, .screenTimeWeek, .categories, .breaks, .appTime, .mostUsed, .focusTime,
    ]

    /// Filled by the `gh` tool, which is worth running only for these.
    static let githubKinds: Set<WidgetKind> = [.github, .githubReviews, .githubActions, .contributions]

    /// The developer module that collects this widget's data.
    var developerModule: ModuleID? {
        switch self {
        case .git: .git
        case .devServers: .devServers
        case .containers: .docker
        case .aiUsage: .aiUsage
        case .wifiSignal: .wifi
        default: nil
        }
    }

    /// Charts need steady readings, so these keep sampling even when only a system widget shows them.
    var keepsHistory: Bool {
        self == .fans || self == .diskActivity
    }
}

public extension MonitorDemand {
    /// What a set of widgets reads. A kind not listed here needs nothing from the monitor.
    init(widgets kinds: Set<WidgetKind>) {
        self.init()
        cpu = !kinds.isDisjoint(with: [.activity])
        memory = !kinds.isDisjoint(with: [.activity, .macHealth, .uptime])
        gpu = kinds.contains(.activity)
        network = kinds.contains(.network)
        networkApps = kinds.contains(.network)
        disk = !kinds.isDisjoint(with: [.storage, .diskActivity, .macHealth, .activity])
        battery = !kinds.isDisjoint(with: [.battery, .todayAtAGlance, .macHealth])
        sensors = !kinds.isDisjoint(with: [.temperature, .fans, .macHealth])
        sensorDetail = sensors ? .full : .summary
        widgetTemperatures = kinds.contains(.temperature)
        slowProcesses = !kinds.isDisjoint(with: [.activity, .topApps])
        developer = Set(kinds.compactMap(\.developerModule))
        devices = kinds.contains(.devices)
        timeMachine = !kinds.isDisjoint(with: [.timeMachine, .macHealth])
    }

    /// Everything either side asks for.
    func adding(_ other: MonitorDemand) -> MonitorDemand {
        var both = self
        both.cpu = cpu || other.cpu
        both.memory = memory || other.memory
        both.network = network || other.network
        both.networkApps = networkApps || other.networkApps
        both.disk = disk || other.disk
        both.battery = battery || other.battery
        both.gpu = gpu || other.gpu
        both.sensors = sensors || other.sensors
        both.sensorDetail = max(sensorDetail, other.sensorDetail)
        both.widgetTemperatures = widgetTemperatures || other.widgetTemperatures
        both.processes = processes || other.processes
        both.slowProcesses = slowProcesses || other.slowProcesses
        both.liveApps = liveApps || other.liveApps
        both.developer = developer.union(other.developer)
        both.developerLive = developerLive || other.developerLive
        both.devices = devices || other.devices
        both.timeMachine = timeMachine || other.timeMachine
        both.nowPlaying = nowPlaying || other.nowPlaying
        both.paces = Dictionary(uniqueKeysWithValues: SampleKind.allCases.compactMap { kind in
            Self.pace(kind, of: self, other).map { (kind, $0) }
        })
        return both
    }

    /// The quicker of two paces for a metric. A side that does not read it has no say; one that reads it on every
    /// tick wins.
    private static func pace(_ kind: SampleKind, of one: MonitorDemand, _ two: MonitorDemand) -> TimeInterval? {
        func each(_ demand: MonitorDemand) -> TimeInterval {
            guard demand.wants(kind) else { return .infinity }
            return demand.paces[kind] ?? 0
        }
        let quickest = min(each(one), each(two))
        return quickest == 0 || quickest == .infinity ? nil : quickest
    }

    func wants(_ kind: SampleKind) -> Bool {
        switch kind {
        case .cpu: cpu
        case .memory: memory
        case .gpu: gpu
        case .diskActivity: disk
        case .sensors: sensors
        }
    }

    /// What this asks for that `other` does not read already.
    func subtracting(_ other: MonitorDemand) -> MonitorDemand {
        var rest = MonitorDemand()
        rest.cpu = cpu && !other.cpu
        rest.memory = memory && !other.memory
        rest.network = network && !other.network
        rest.disk = disk && !other.disk
        rest.battery = battery && !other.battery
        rest.gpu = gpu && !other.gpu
        rest.sensors = sensors && (!other.sensors || sensorDetail > other.sensorDetail)
        rest.sensorDetail = sensorDetail
        rest.widgetTemperatures = widgetTemperatures && !other.widgetTemperatures
        rest.slowProcesses = slowProcesses && !other.slowProcesses && !other.processes
        return rest
    }

    /// True when `SystemMonitor` has something to sample. Developer modules, devices and backups read at their own
    /// pace.
    var readsSamples: Bool {
        cpu || memory || network || disk || battery || gpu || sensors || processes || slowProcesses
    }
}
