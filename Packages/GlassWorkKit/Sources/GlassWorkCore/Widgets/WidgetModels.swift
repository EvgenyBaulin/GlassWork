import Foundation

public enum WidgetSize: String, CaseIterable, Sendable {
    case small, medium, large, extraLarge

    /// Points, as macOS draws widgets.
    public var width: Double {
        switch self {
        case .small: 170
        case .medium, .large: 364
        case .extraLarge: 760
        }
    }

    public var height: Double {
        switch self {
        case .small, .medium: 170
        case .large, .extraLarge: 382
        }
    }
}

/// Every widget. The raw value is the WidgetKit kind.
public enum WidgetKind: String, CaseIterable, Sendable, Identifiable {
    case activity, battery, macHealth, storage, temperature, topApps, network
    /// Kept under its first identifier so widgets already on the desktop keep working.
    case uptime = "io.github.evgenybaulin.glasswork.uptime"
    case screenTime, commands, endpoints, githubReviews, githubActions, contributions
    case digitalClock, modularClock, calendarMonth, upNext, endsIn, todo, note, timer, countdown, yearInDots, moon,
         daylight
    case clock, numeralsClock, minimalClock, flipClock, skyClock, dayAndNight
    case weekend, progress, stopwatch, pomodoro, focusTime, wordOfDay
    case fans, weather, rates, git, devServers, containers, aiUsage
    case devices, wifiSignal, diskActivity, timeMachine
    case screenTimeWeek, categories, breaks, appTime, mostUsed
    case nowPlaying, lyrics
    case github, todayAtAGlance
    case photoFrame, onThisDay, birthdays

    public var id: String {
        rawValue
    }
}

/// Everything widgets show, written by the app into the shared container.
public struct WidgetSnapshot: Codable, Sendable, Equatable {
    public static let key = "widgets"

    public var date: Date
    /// How the app writes temperatures, which the widgets follow.
    public var temperatureUnit: TemperatureUnit?
    public var hardwareOptions: [String: [String: String]]?
    public var temperatureSource: String?
    public var networkUsesSelectedInterface: Bool?
    public var batteryUsesAccessories: Bool?
    /// The clock and week start the user chose, which the widgets follow. Nil in earlier snapshots: System.
    public var regional: RegionalSettings?
    public var cpu: CPUSample?
    public var cpuInfo: CPUInfo?
    public var memory: MemorySample?
    public var gpu: GPUSample?
    public var battery: BatterySample?
    public var volumes: [DiskVolume] = []
    public var network: NetworkSample?
    /// Address, totals and histories behind the Network widget. Nil in snapshots from earlier versions.
    public var networkDetails: WidgetNetwork?
    public var sensors: SensorSample?
    public var processes: [ProcessUsage] = []
    /// Apps with their helpers added up, under the name people know them by. Heaviest first.
    public var apps: [ProcessUsage]?
    /// The same apps ranked by memory. `apps` is cut after the busiest ones, which hides a quiet but large app.
    public var memoryApps: [ProcessUsage]?
    public var everyday = EverydayData()
    public var events: [AgendaEvent] = []
    public var calendarOptions: CalendarOptions?
    /// Catalogs and bounded source data for independently configured desktop widgets.
    public var instanceData: WidgetInstanceData?
    /// Set only on a projected entry, so the first selected city becomes the primary clock.
    public var usesSelectedClockCity: Bool?
    /// Per-entry markers for the month grid. Nil preserves the earlier unmarked grid.
    public var calendarEventDays: Set<Int>?
    /// Events over the next two weeks, for the days after today in Up Next. Nil in snapshots from earlier versions,
    /// where `events` stands in.
    public var outlook: [AgendaEvent]?
    public var todos: [TodoItem] = []
    /// How many reminders there are in all, since `todos` is capped. Nil in snapshots from earlier versions.
    public var todoSummary: WidgetTodoSummary?
    public var todoOptions: TodoOptions?
    public var weatherOptions: WeatherOptions?
    public var worldClockOptions: WorldClockOptions?
    /// Nil in snapshots from earlier versions, which the widgets read as granted.
    public var eventsAccess: DataAccess?
    /// Nil in snapshots from earlier versions, which the widgets read as granted.
    public var remindersAccess: DataAccess?
    public var bootTime: Date?
    public var screenTime = ScreenTimeLog()
    public var commands: [UserCommand] = []
    public var commandResults: [UUID: CommandResult] = [:]
    /// When each running command started. Nil in snapshots from earlier versions.
    public var commandRuns: [UUID: Date]?
    public var endpoints: [Endpoint] = []
    public var endpointChecks: [UUID: [EndpointCheck]] = [:]
    /// Uptime, percentiles and the last day's bars per endpoint. Nil in snapshots from earlier versions.
    public var endpointStats: [UUID: EndpointStats]?
    /// True while this Mac is offline: the checks are paused and the results shown are the previous ones.
    public var endpointsOffline: Bool?
    public var reviews: [PullRequest] = []
    /// Completed reviews by local calendar day. Nil in snapshots written before history was collected.
    public var reviewedDays: [ReviewDay]?
    public var runs: [WorkflowRun] = []
    public var contributions: [ContributionDay] = []
    /// Totals and busiest repositories behind the calendar. Nil in snapshots from earlier versions.
    public var contributionSummary: ContributionSummary?
    /// Whether `gh` is there and signed in, for the widgets that list its data. Nil in earlier snapshots.
    public var githubAccess: WidgetGitHub.Access?
    /// Your pull requests and the ones waiting for you. Nil until `gh` has answered.
    public var github: WidgetGitHub?
    /// The first weather place, used by the sun-based clocks; nil until one is saved.
    public var place: WeatherPlace?
    /// Today's word first, then the days before.
    public var words: [WordOfDay] = []
    /// Optional so a snapshot written by an earlier version still decodes until the next refresh.
    public var fans: WidgetFanState?
    /// Each fan's speed over the last ten minutes.
    public var fanHistory: [Int: [History<Double>.Point]]?
    /// Optional so a snapshot written by an earlier version still decodes: nil is CPU, sized to the widget.
    public var topAppsOptions: TopAppsOptions?
    public var topAppsHasRankingOverride: Bool?
    /// Means for the selected window, separate from the current readings used by Activity.
    public var topAppsAverages: [ProcessUsage]?
    /// Memory in use over the last hour, for the Mac Health chart. Nil in snapshots from earlier versions.
    public var memoryHistory: [History<Double>.Point]?
    /// Kernel memory pressure as a share over the last hour. Nil in snapshots from earlier versions.
    public var memoryPressureHistory: [History<Double>.Point]?
    /// The selected temperature source in Celsius over the last hour. Nil in snapshots from earlier versions.
    public var temperatureHistory: [History<Double>.Point]?
    public var diskActivity: DiskActivity?
    /// The last minute, sampled finely.
    public var diskMinute: WidgetDiskHistory?
    /// The last five minutes, averaged.
    public var diskLonger: WidgetDiskHistory?
    public var weather: WidgetWeather?
    public var rates: WidgetRates?
    public var git: GitReading?
    /// Which repositories the Git widget lists and what counts as to do. Nil in snapshots from before this existed.
    public var gitOptions: WidgetGitOptions?
    /// The repository picked in the XL Git widget; nil shows the first one.
    public var gitSelected: String?
    public var devServers: DevServerReading?
    public var docker: DockerReading?
    /// Nil until inventory is read and in snapshots from earlier versions.
    public var dockerInventory: DockerInventory?
    public var aiUsage: AIUsageReading?
    public var wifi: WiFiReading?
    /// Signal over the last ten minutes, on `WiFiSignal`'s scale.
    public var wifiHistory: [History<Double>.Point]?
    /// Round trip to the default gateway in ms, read every 30 s. Nil when unknown and in older snapshots.
    public var wifiPing: Double?
    /// All Ethernet fields are optional for snapshots written before wired links were shown.
    public var ethernet: EthernetReading?
    public var ethernetHistory: [History<Double>.Point]?
    public var ethernetPing: Double?
    /// Fraction of lost replies in the last twenty router probes; nil before the first probe.
    public var ethernetLoss: Double?
    public var devices: [DeviceBattery]?
    public var timeMachine: TimeMachineStatus?
    /// Written to its own file by the app, so it is nil in the shared snapshot itself.
    public var nowPlaying: NowPlayingWidgetData?
    /// Photos and birthdays the user turned on. The images themselves have their own files.
    public var personal: PersonalWidgetData?
    /// Filled by the extension with the images one timeline entry draws; never written to the snapshot file.
    public var photoImages: [String: Data]?

    public init(date: Date) {
        self.date = date
    }
}

public extension WidgetSnapshot {
    /// What uses the CPU, by app. Raw processes stand in until apps have been read twice: CPU needs two reads.
    var topUsage: [ProcessUsage] {
        guard let apps, apps.contains(where: { $0.cpu > 0 }) else { return processes }
        return apps
    }
}

/// How WidgetKit widgets refresh, and the data some of them show. Old files may hold keys of removed features:
/// decoding skips them and `SettingsFile` writes them back untouched.
public struct WidgetSettings: Codable, Sendable, Equatable {
    /// What the picker in Settings offers, in seconds.
    public static let refreshChoices = [60, 300, 900, 1800, 3600]

    public var refreshSeconds = 60

    /// The interval to use: a hand-edited 0 or a negative number must not make a timer spin.
    public var heartbeatSeconds: Int {
        max(refreshSeconds, Self.refreshChoices[0])
    }

    public var tracksScreenTime = false
    /// The hour a Screen Time day starts, 0 to 6. Work after midnight then still counts for the evening before.
    public var dayStartHour = 0
    public var commands: [UserCommand] = []
    public var endpoints: [Endpoint] = []
    public var wordOfDay = WordOfDaySettings()
    public var git = GitWidgetSettings()

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case refreshSeconds, tracksScreenTime, dayStartHour, commands, endpoints, wordOfDay, git
    }

    /// Every key is optional: a settings file written before a key existed must still load.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        refreshSeconds = try container.decodeIfPresent(Int.self, forKey: .refreshSeconds) ?? 60
        tracksScreenTime = try container.decodeIfPresent(Bool.self, forKey: .tracksScreenTime) ?? false
        dayStartHour = try min(max(container.decodeIfPresent(Int.self, forKey: .dayStartHour) ?? 0, 0), 6)
        commands = try container.decodeIfPresent([UserCommand].self, forKey: .commands) ?? []
        endpoints = try container.decodeIfPresent([Endpoint].self, forKey: .endpoints) ?? []
        wordOfDay = (try? container.decodeIfPresent(WordOfDaySettings.self, forKey: .wordOfDay)) ?? WordOfDaySettings()
        git = (try? container.decodeIfPresent(GitWidgetSettings.self, forKey: .git)) ?? GitWidgetSettings()
    }
}

/// Reminder counts that stay right when the list in a snapshot is cut short.
public struct WidgetTodoSummary: Codable, Sendable, Equatable {
    public static let openLimit = 40
    public static let doneLimit = 10

    public var open: Int
    public var done: Int

    public init(open: Int, done: Int) {
        self.open = open
        self.done = done
    }

    public var total: Int {
        open + done
    }

    /// Open items first, each kind cut to its limit, so a long list cannot grow the snapshot file.
    public static func capped(_ items: [TodoItem]) -> (items: [TodoItem], summary: WidgetTodoSummary) {
        let open = items.filter { !$0.isCompleted }
        let done = items.filter(\.isCompleted)
        return (
            Array(open.prefix(openLimit)) + Array(done.prefix(doneLimit)),
            WidgetTodoSummary(open: open.count, done: done.count)
        )
    }
}
