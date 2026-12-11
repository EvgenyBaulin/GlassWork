import Foundation

public enum IslandEventKind: String, CaseIterable, Sendable {
    case meeting, inProgress, timers, systemAlert, network, build, devServers, charging
    case keepAwake, focus, nowPlaying, weather, copied, shelfDrop
    case downloads, airPods, volume, agents

    public var importance: Int {
        Self.allCases.firstIndex(of: self)!
    }
}

public enum IslandNetworkDetail: Sendable, Equatable {
    case wifiLost(WiFiReading)
    case vpnOff(VPNReading)
    case pingRecovered(PingOutcome)
    /// Network protection paused traffic; the country of the public IP when known.
    case trafficPaused(country: String?)
    case trafficResumed
}

public enum IslandDeveloperDetail: Sendable, Equatable {
    case containerExited(DockerContainer)
    case serverAppeared(DevServer)
}

/// Sound and screen levels, read when they change.
public struct SystemLevels: Sendable, Equatable {
    /// From 0 to 1; nil when the output has no volume of its own, as a digital output.
    public var volume: Double?
    public var isMuted = false
    public var outputName: String?
    /// From 0 to 1; nil without a built-in display or when the system does not say.
    public var brightness: Double?

    public var isSilent: Bool {
        isMuted || volume == 0
    }

    public init(volume: Double? = nil, isMuted: Bool = false, outputName: String? = nil, brightness: Double? = nil) {
        self.volume = volume
        self.isMuted = isMuted
        self.outputName = outputName
        self.brightness = brightness
    }
}

public enum IslandLevel: Sendable, Equatable {
    case volume, brightness
}

public struct IslandSystemAlert: Sendable, Equatable {
    public var averageCPU: Double?
    public var topProcess: ProcessUsage?
    public var lowSpaceVolume: DiskVolume?

    public init(averageCPU: Double?, topProcess: ProcessUsage?, lowSpaceVolume: DiskVolume?) {
        self.averageCPU = averageCPU
        self.topProcess = topProcess
        self.lowSpaceVolume = lowSpaceVolume
    }
}

public enum IslandDetail: Sendable, Equatable {
    case meeting(AgendaEvent)
    case inProgress(AgendaEvent)
    /// End dates preserve remaining time and overrun; paused timers retain their remaining duration.
    case timers([CountdownTimer])
    case systemAlert(IslandSystemAlert)
    case network(IslandNetworkDetail)
    case devServers(IslandDeveloperDetail)
    /// An Xcode build running, or one that just ended.
    case build(BuildReading)
    case charging(BatterySample)
    /// Only GlassWork's own mode, with its scheduled end.
    case keepAwake(endsAt: Date)
    case nowPlaying(NowPlayingSession)
    /// Rain coming or under way, from the hourly forecast.
    case weather(IslandRain)
    case copied(ClipboardEntry)
    /// Volume or brightness just changed: the one that did leads.
    case levels(SystemLevels, changed: IslandLevel)
    /// Files being downloaded, and those that finished meanwhile.
    case downloads([DockFile])
    /// Sound moved to headphones; their batteries, when known.
    case headphones(name: String, batteries: [DeviceBattery])
    /// A Focus mode turned on or off; an off event names the mode that ended.
    case focus(FocusReading)
    /// Files just dropped on the shelf at the notch; drops that follow each other add up.
    case shelfDrop(count: Int)
}

public struct IslandEvent: Identifiable, Equatable, Sendable {
    public var id: String
    public var kind: IslandEventKind
    public var since: Date
    public var expires: Date?
    public var context = IslandContext()
    public var detail: IslandDetail

    public init(id: String, kind: IslandEventKind, since: Date, expires: Date? = nil, detail: IslandDetail) {
        self.id = id
        self.kind = kind
        self.since = since
        self.expires = expires
        self.detail = detail
    }

    /// Transition alerts survive subsequent snapshots until expiry, recovery or dismissal.
    var isTransition: Bool {
        switch detail {
        case .network, .devServers, .charging, .copied, .levels, .headphones, .focus, .shelfDrop, .weather: true
        case .build: expires != nil
        // Finished downloads stay for their moment; ones in progress follow each reading.
        case .downloads: expires != nil
        default: false
        }
    }
}
