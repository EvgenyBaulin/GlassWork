import Foundation

/// A value snapshot. Nil readings mean unavailable, rather than disconnected or empty.
public struct IslandInput: Sendable, Equatable {
    public var calendarEvents: [AgendaEvent] = []
    public var timers: [CountdownTimer] = []
    public var sensors: SensorSample?
    public var processes: [ProcessUsage] = []
    public var volumes: [DiskVolume] = []
    public var alerts = AlertSettings()
    public var hardwareOptions: [String: [String: String]] = [:]
    /// No shared disk alert threshold exists. Decimal bytes match Finder's capacity units.
    public var lowSpaceBytes: UInt64 = 10_000_000_000
    public var wifi: WiFiReading?
    public var vpn: VPNReading?
    /// Network protection has paused traffic.
    public var isTrafficPaused = false
    /// The country of the public IP at the last protection check.
    public var publicCountry: String?
    public var ping: PingOutcome?
    public var previousPing: PingOutcome?
    public var pingHost: String?
    public var docker: DockerReading?
    public var devServers: DevServerReading?
    public var build: BuildReading?
    public var battery: BatterySample?
    public var isKeepingAwake = false
    public var keepAwakeEnds: Date?
    public var keepAwakeIncludesDisplay: Bool?
    public var nowPlaying: NowPlayingSession?
    public var clipboardEntry: ClipboardEntry?
    public var artwork: Data?
    public var outputDevice: String?
    /// Which parts of the track the opened island shows.
    public var nowPlayingOptions = NowPlayingOptions()
    /// The caller supplies a thumbnail; building events never reads the history folder.
    public var clipboardPreview: Data?
    public var clipboardImageURL: URL?
    /// Filled by the host, which listens for changes; nil when it does not.
    public var levels: SystemLevels?
    /// The Downloads folder's newest files, from the same reader as the Dock's stack.
    public var downloads: [DockFile] = []
    /// Connected accessories, read every few minutes; matched to headphones by name.
    public var deviceBatteries: [DeviceBattery] = []
    /// Filled by the host, which watches the system's Focus files; nil when it cannot read them.
    public var focus: FocusReading?
    /// Rain coming or under way at the first Weather place; nil when none, or when the module is off or has no
    /// place. Read when the snapshot is taken, so two snapshots compare what was true at their own moments.
    public var rain: IslandRain?
    /// For the opened island's mini widgets.
    public var cpu: CPUSample?
    public var memory: MemorySample?
    public var weather: WeatherReport?
    public var weatherOptions = WeatherOptions()
    /// The configured pairs in order, those with a quote.
    public var rates: [RateQuote] = []
    public var ratesSettings = RatesSettings()
    /// The host decides whether automatic opening would interrupt the current app.
    public var suppressesAutomaticExpansion = false

    public mutating func applySources(_ settings: IslandSettings) {
        if let ids = settings.calendarIDs {
            let selected = Set(ids)
            calendarEvents = calendarEvents.filter { $0.calendarID.map(selected.contains) ?? false }
        }
        deviceBatteries = DeviceSelection(options: settings.deviceOptions).filter(deviceBatteries)
    }

    public init() {}

    /// Copies existing readings without initiating screen access, sampling or permission requests.
    @MainActor
    public init(monitor: SystemMonitor, alerts: AlertSettings = AlertSettings()) {
        calendarEvents = monitor.agenda.events
        timers = monitor.everyday.data.timers
        sensors = monitor.sensors
        processes = TopAppsOptions(options: monitor.hardwareOptions[ModuleID.cpu.rawValue] ?? [:]).project(
            monitor.processes,
            cores: monitor.cpuInfo.performanceCores + monitor.cpuInfo.efficiencyCores,
            limit: 128
        )
        volumes = monitor.volumes
        self.alerts = alerts
        wifi = monitor.developer.wifi
        vpn = monitor.developer.vpn
        isTrafficPaused = monitor.netGuard?.display.isBlocked == true
        publicCountry = monitor.netGuard?.coordinator.lastResult?.country
        ping = monitor.developer.ping.latest?.outcome
        previousPing = monitor.developer.ping.samples.dropLast().last?.outcome
        pingHost = monitor.developer.options.pingHost
        docker = monitor.developer.docker
        devServers = monitor.developer.devServers
        hardwareOptions = monitor.hardwareOptions
        battery = monitor.battery
        cpu = monitor.cpu
        memory = monitor.memory
        weather = monitor.weather.primaryReport
        weatherOptions = monitor.weather.settings.options
        ratesSettings = monitor.rates.settings
        rates = monitor.rates.settings.pairs.compactMap(monitor.rates.snapshot.quote(for:))
        isKeepingAwake = monitor.everyday.isKeepingAwake
        keepAwakeEnds = monitor.everyday.keepAwakeEnds
        keepAwakeIncludesDisplay = !monitor.everyday.letsDisplaySleep
        nowPlaying = monitor.nowPlaying.session
        artwork = monitor.nowPlaying.options.showsArtwork ? monitor.nowPlaying.artwork : nil
        outputDevice = monitor.nowPlaying.outputDevice
        nowPlayingOptions = monitor.nowPlaying.options
        clipboardEntry = monitor.clipboard.history.entries.first
        deviceBatteries = monitor.displayedDevices
        rain = monitor.weather.isActive ? IslandRain.reading(from: monitor.weather.primaryReport, now: Date()) : nil
        rain?.weatherOptions = monitor.weather.settings.options
        clipboardImageURL = clipboardEntry.flatMap { monitor.clipboard.imageURL(for: $0) }
    }
}
