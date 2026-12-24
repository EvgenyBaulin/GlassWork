import GlassWorkCore

/// The groups the gallery can be filtered by.
public enum WidgetCategory: CaseIterable, Identifiable, Sendable {
    case all, yourMac, yourDay, media, clocks, weatherAndRates, developer

    public var id: Self {
        self
    }

    var title: String {
        switch self {
        case .all: loc("All")
        case .yourMac: loc("Your Mac")
        case .yourDay: loc("Your Day")
        case .media: loc("Media")
        case .clocks: loc("Clocks")
        case .weatherAndRates: loc("Weather and Rates")
        case .developer: loc("Developer")
        }
    }
}

extension WidgetKind {
    /// The widgets the gallery shows first, in the order of the design.
    static let galleryHighlights: [WidgetKind] = [.weather, .activity, .git, .upNext, .nowPlaying, .rates]

    /// The sizes the preview opens at. Everything starts small except the widgets that are wide by nature.
    var galleryDefaultSize: WidgetSize {
        self == .rates ? .medium : .small
    }

    var galleryCategory: WidgetCategory {
        switch self {
        case .activity, .battery, .macHealth, .storage, .temperature, .topApps, .network, .uptime, .fans, .devices,
             .wifiSignal, .diskActivity, .timeMachine, .screenTime, .screenTimeWeek, .categories, .breaks, .appTime,
             .mostUsed, .focusTime:
            .yourMac
        case .calendarMonth, .upNext, .endsIn, .todo, .note, .timer, .countdown, .yearInDots, .weekend, .progress,
             .stopwatch, .pomodoro, .wordOfDay, .todayAtAGlance, .photoFrame, .onThisDay, .birthdays:
            .yourDay
        case .nowPlaying, .lyrics: .media
        case .digitalClock, .modularClock, .clock, .numeralsClock, .minimalClock, .flipClock, .skyClock,
             .dayAndNight, .moon, .daylight:
            .clocks
        case .weather, .rates: .weatherAndRates
        case .git, .github, .githubReviews, .githubActions, .contributions, .devServers, .containers, .aiUsage,
             .commands, .endpoints:
            .developer
        }
    }

    /// Whether the old widget settings hold choices for this widget.
    var hasWidgetOptions: Bool {
        if sharedSettingsModule != nil { return true }
        switch self {
        case .screenTime, .screenTimeWeek, .categories, .breaks, .appTime, .mostUsed, .commands, .endpoints,
             .wordOfDay, .photoFrame, .onThisDay, .birthdays:
            return true
        default:
            return false
        }
    }

    /// A widget with no choices of its own leads to the page of the feature it shows, where there is one.
    var featurePageModule: ModuleID? {
        if hasWidgetOptions { return nil }
        return switch self {
        case .yearInDots, .weekend, .progress, .focusTime, .github, .githubReviews, .githubActions, .contributions: nil
        default: module
        }
    }

    /// One line under the name in the gallery.
    var gallerySummary: String {
        switch self {
        case .weather: loc("widget.weather.summary")
        case .activity: loc("CPU, memory and GPU as three rings")
        case .git: loc("Changes and branch of your repositories")
        case .upNext: loc("Your next event and the time until it starts")
        case .nowPlaying: loc("Song, artist and play controls")
        case .rates: loc("The rates you follow, with today's change")
        default: otherSummary
        }
    }

    /// The longer text of the selected widget, where there is one.
    var galleryDetail: String? {
        self == .weather
            ? loc("widget.weather.detail")
            : nil
    }

    private var otherSummary: String {
        switch self {
        case .battery: loc("Charge, power source and time left")
        case .macHealth: loc("How long the Mac has run, memory and swap")
        case .storage: loc("Free space on every drive")
        case .temperature: loc("Sensor temperatures and fan speeds")
        case .topApps: loc("The apps that use the most CPU")
        case .network: loc("Download and upload speed")
        case .uptime: loc("How long since the last restart")
        case .fans: loc("Fan speeds and the mode they run in")
        case .devices: loc("Battery of your Bluetooth devices")
        case .wifiSignal: loc("Wi-Fi signal and delay over the last minutes")
        case .diskActivity: loc("Reads and writes of the disk")
        case .timeMachine: loc("Last backup and its state")
        case .screenTime: loc("Time on the Mac today")
        case .screenTimeWeek: loc("Time on the Mac for each day of the week")
        case .categories: loc("Screen time split by kind of app")
        case .breaks: loc("Time since your last break")
        case .appTime: loc("Screen time of one app")
        case .mostUsed: loc("The apps you used the most today")
        case .focusTime: loc("Your longest stretch of focus today")
        case .calendarMonth: loc("The month with today marked")
        case .endsIn: loc("Time left in the current event")
        case .todo: loc("Your reminders to do")
        case .note: loc("A short note on the desktop")
        case .timer: loc("A countdown timer")
        case .countdown: loc("Days left to a date that matters")
        case .yearInDots: loc("Every day of the year as a dot")
        case .weekend: loc("Time left until the weekend")
        case .progress: loc("How far the day, week, month and year have gone")
        case .stopwatch: loc("Count time up and keep laps")
        case .pomodoro: loc("Focus and break periods")
        case .wordOfDay: loc("A new word every day")
        case .todayAtAGlance: loc("Events, reminders and weather of today")
        case .photoFrame: loc("Your photos, one after another")
        case .onThisDay: loc("A photo from this day in earlier years")
        case .birthdays: loc("Birthdays coming up")
        case .lyrics: loc("Lyrics of the song that plays")
        case .digitalClock: loc("The time in big digits")
        case .modularClock: loc("The time with the date and the day")
        case .clock: loc("A classic round clock")
        case .numeralsClock: loc("A round clock with numerals")
        case .minimalClock: loc("A round clock with no marks")
        case .flipClock: loc("A flip clock")
        case .skyClock: loc("A clock that follows the sky")
        case .dayAndNight: loc("The day and the night on a map")
        case .moon: loc("The phase of the Moon")
        case .daylight: loc("Sunrise, sunset and daylight left")
        case .github: loc("Your pull requests and the ones waiting for you")
        case .githubReviews: loc("Pull requests waiting for your review")
        case .githubActions: loc("The latest GitHub Actions runs")
        case .contributions: loc("Your GitHub contributions as a calendar")
        case .devServers: loc("Dev servers listening on your Mac")
        case .containers: loc("Docker containers and their state")
        case .aiUsage: loc("Your usage limits at a glance")
        case .commands: loc("Your commands, one click to run")
        case .endpoints: loc("Whether your addresses answer")
        case .weather, .activity, .git, .upNext, .nowPlaying, .rates: gallerySummary
        }
    }
}

extension WidgetKind {
    var sharedSettingsModule: ModuleID? {
        switch self {
        case .calendarMonth, .upNext, .todayAtAGlance: .calendar
        case .endsIn: .endsIn
        case .git: .git
        case .aiUsage: .aiUsage
        case .containers: .docker
        case .devServers: .devServers
        case .github, .githubReviews, .githubActions: .github
        case .rates: .rates
        case .activity: .overview
        case .macHealth: .memory
        case .storage, .diskActivity: .disk
        case .temperature: .sensors
        case .topApps: .cpu
        case .network: .network
        case .devices: .deviceBatteries
        case .battery: .battery
        case .fans: .fans
        case .todo: .todos
        case .weather: .weather
        case .nowPlaying, .lyrics: .nowPlaying
        case .clock, .numeralsClock, .minimalClock, .flipClock, .digitalClock, .modularClock: .worldClocks
        default: nil
        }
    }
}
