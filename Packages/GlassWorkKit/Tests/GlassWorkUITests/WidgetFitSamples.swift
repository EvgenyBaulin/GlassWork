import Foundation
@testable import GlassWorkCore
@testable import GlassWorkUI

/// Full sample data for every widget, so the fit guard draws each one with all it can show.
@MainActor
enum WidgetFitSamples {
    static func snapshot(for kind: WidgetKind) -> WidgetSnapshot {
        switch kind {
        case .fans: DataSamples.fanSnapshot
        case .weather: DataSamples.weather
        case .rates: DataSamples.rates
        case .git: DataSamples.git
        case .devServers: DataSamples.devServers
        case .containers: DataSamples.containers
        case .devices: DataSamples.devices
        case .wifiSignal: DataSamples.wifi
        case .diskActivity: DataSamples.disk
        case .timeMachine: DataSamples.timeMachine(DataSamples.backedUp)
        case .github: DataSamples.github
        case .todayAtAGlance: DataSamples.today
        case .photoFrame, .onThisDay, .birthdays: DataSamples.personal
        case .screenTime, .screenTimeWeek, .categories, .breaks, .appTime, .mostUsed: DataSamples.screenTime
        case .macHealth: MacHealthSnapshotTests.healthy
        case .aiUsage: aiUsageFitSample(at: sampleNow)
        case .todo: todos
        case .nowPlaying, .lyrics: nowPlaying
        case .network: network
        default: general
        }
    }

    /// The machine itself, the clocks and the everyday data.
    static var general: WidgetSnapshot {
        var snapshot = WidgetSnapshot(date: sampleNow)
        snapshot.cpu = CPUSample(total: 0.27, user: 0.18, system: 0.09, idle: 0.73, cores: [0.3, 0.2])
        snapshot.memory = VMCounters(
            pageSize: 16384, free: 100_000, wired: 200_000, compressor: 100_000,
            purgeable: 1000, external: 200_000, internal: 900_000
        ).sample(total: 36_000_000_000, swapUsed: 1_200_000_000, swapTotal: 2_000_000_000, pressure: .normal)
        snapshot.gpu = GPUSample(name: "Apple M3 Pro", device: 0.17, renderer: 0.15, tiler: 0.12, memoryInUse: 0)
        snapshot.battery = BatterySample(
            charge: 0.82, isCharging: true, isOnAC: true, minutesRemaining: 65,
            health: 0.91, cycleCount: 312, temperature: 31, adapterWatts: 96
        )
        snapshot.volumes = [
            DiskVolume(
                name: "Macintosh HD", path: "/", total: 494_000_000_000, free: 182_000_000_000,
                isInternal: true, isEjectable: false
            ),
            DiskVolume(
                name: "Backup", path: "/Volumes/Backup", total: 2_000_000_000_000, free: 1_210_000_000_000,
                isInternal: false, isEjectable: true
            ),
            DiskVolume(
                name: "Archive", path: "/Volumes/Archive", total: 4_000_000_000_000, free: 900_000_000_000,
                isInternal: false, isEjectable: true
            ),
        ]
        snapshot.network = NetworkSample(
            download: 2_400_000, upload: 300_000,
            interfaces: [NetworkSample.Interface(name: "en0", download: 2_400_000, upload: 300_000)],
            sessionReceived: 0, sessionSent: 0
        )
        snapshot.sensors = DataSamples.sensors()
        snapshot.processes = processes
        snapshot.apps = processes
        snapshot.memoryApps = processes
        snapshot.place = WeatherPlace(id: 1, name: "Moscow", country: "Russia", latitude: 55.75, longitude: 37.62)
        snapshot.everyday.note = "Ship the widgets\nCall the bank\nBook the flights"
        snapshot.everyday.dates = [
            ImportantDate(title: "Launch day", date: sampleNow.addingTimeInterval(86400 * 12)),
            ImportantDate(title: "Holiday", date: sampleNow.addingTimeInterval(86400 * 40)),
        ]
        snapshot.everyday.cities = [
            WorldCity(name: "London", timeZone: "Europe/London"),
            WorldCity(name: "Tokyo", timeZone: "Asia/Tokyo"),
            WorldCity(name: "New York", timeZone: "America/New_York"),
            WorldCity(name: "Sydney", timeZone: "Australia/Sydney"),
            WorldCity(name: "Dubai", timeZone: "Asia/Dubai"),
            WorldCity(name: "Lima", timeZone: "America/Lima"),
        ]
        var stopwatch = Stopwatch()
        stopwatch.accumulated = 754
        snapshot.everyday.stopwatch = stopwatch
        var pomodoro = PomodoroSession()
        pomodoro.start(at: sampleNow.addingTimeInterval(-40 * 60))
        pomodoro.history = [
            ScreenTimeLog.dayKey(sampleNow.addingTimeInterval(-86400)): 6,
            ScreenTimeLog.dayKey(sampleNow.addingTimeInterval(-2 * 86400)): 3,
        ]
        snapshot.everyday.pomodoro = pomodoro
        snapshot.screenTime = DataSamples.screenTime.screenTime
        snapshot.words = words
        snapshot.events = (0 ..< 6).map { index in
            AgendaEvent(
                id: "\(index)",
                title: ["Standup", "Yoga", "Design review", "Lunch", "Planning", "Dentist"][index],
                start: sampleNow.addingTimeInterval(Double(index) * 5400 - 600),
                end: sampleNow.addingTimeInterval(Double(index) * 5400 + 900)
            )
        }
        snapshot.events += [
            AgendaEvent(
                id: "now-1", title: "Interview", start: sampleNow.addingTimeInterval(-1200),
                end: sampleNow.addingTimeInterval(1500)
            ),
            AgendaEvent(
                id: "now-2", title: "Planning with the whole team", start: sampleNow.addingTimeInterval(-300),
                end: sampleNow.addingTimeInterval(2400)
            ),
        ]
        snapshot.everyday.timers = [
            CountdownTimer(title: "Tea", duration: 300, start: sampleNow),
            CountdownTimer(title: "Laundry", duration: 2700, start: sampleNow),
            CountdownTimer(title: "Oven", duration: 1200, start: sampleNow),
        ]
        snapshot.todos = todos.todos
        snapshot.todoSummary = todos.todoSummary
        github(into: &snapshot)
        developer(into: &snapshot)
        snapshot.bootTime = sampleNow.addingTimeInterval(-273_600)
        return snapshot
    }

    private static func github(into snapshot: inout WidgetSnapshot) {
        snapshot.githubAccess = .ready
        snapshot.reviews = (0 ..< 6).map { index in
            PullRequest(
                title: [
                    "Glass cards for the dashboard",
                    "Retry uploads when the network drops",
                    "Widget sizes",
                    "Stream the activity feed",
                    "JSON file watcher",
                    "Add a health endpoint",
                ][index],
                repository: "example/glasswork", number: 140 + index,
                url: "https://github.example.test/example/glasswork/pull/\(140 + index)",
                updatedAt: sampleNow.addingTimeInterval(-Double(index + 1) * 3000),
                createdAt: sampleNow.addingTimeInterval(-Double(index + 1) * 90000)
            )
        }
        let names = ["CI", "Release", "Lint", "Docs"]
        let states: [WorkflowState] = [.passed, .failed, .running, .passed]
        snapshot.runs = (0 ..< 8).map { index in
            let began = sampleNow.addingTimeInterval(-Double(index + 1) * 4000)
            return WorkflowRun(
                id: index, name: names[index % 4], branch: "feat/widget-sizes", state: states[index % 4],
                createdAt: began, repository: "example/glasswork", startedAt: began,
                updatedAt: began.addingTimeInterval(300)
            )
        }
        snapshot.contributions = (0 ..< 371).map { index in
            let month = String(format: "%02d", index / 31 % 12 + 1)
            let day = String(format: "%02d", index % 28 + 1)
            return ContributionDay(date: "2026-\(month)-\(day)", contributions: (index * 7) % 11)
        }
        snapshot.contributionSummary = ContributionSummary(
            commits: 1204, pullRequests: 88, issues: 31,
            repositories: [
                .init(name: "example/glasswork", commits: 640), .init(name: "example/site", commits: 210),
                .init(name: "example/notes", commits: 120), .init(name: "example/dotfiles", commits: 64),
            ]
        )
    }

    private static func developer(into snapshot: inout WidgetSnapshot) {
        var build = UserCommand(name: "Build", command: "make build")
        build.directory = "~/Developer/site"
        let tests = UserCommand(name: "Run tests", command: "make test")
        let deploy = UserCommand(name: "Deploy", command: "make deploy")
        var prod = UserCommand(name: "Deploy prod", command: "make prod")
        prod.asksFirst = true
        snapshot.commands = [build, tests, deploy, prod]
        snapshot.commandResults[build.id] = CommandResult(
            status: 0, duration: 42, tail: "Build succeeded", finishedAt: sampleNow,
            output: "Compiling\nBuild succeeded"
        )
        snapshot.commandResults[tests.id] = CommandResult(
            status: 1, duration: 8, tail: "step 10 ok\nerror: 2 tests failed",
            finishedAt: sampleNow.addingTimeInterval(1),
            output: (1 ... 10).map { "step \($0) ok" }.joined(separator: "\n") + "\nerror: 2 tests failed"
        )
        snapshot.endpoints = [
            "https://status.example.test", "https://api.example.test/health", "https://example.test",
            "https://docs.example.test", "http://localhost:3000/api",
        ].map { Endpoint(url: URL(string: $0)!) }
        for (index, endpoint) in snapshot.endpoints.enumerated() {
            let isDown = index == 0
            snapshot.endpointChecks[endpoint.id] = (0 ..< 12).map { step in
                let failing = isDown && step >= 8
                return EndpointCheck(
                    date: sampleNow.addingTimeInterval(Double(step - 12) * 60),
                    status: failing ? 503 : 200,
                    milliseconds: failing ? nil : 90 + 60 * abs(sin(Double(step + index)))
                )
            }
            var stats = EndpointStats()
            stats.isUp = !isDown
            stats.since = sampleNow.addingTimeInterval(isDown ? -2160 : -5400)
            stats.uptimeDay = isDown ? 0.979 : 1
            stats.uptimeWeek = 0.996
            stats.averageMilliseconds = 182
            stats.p95Milliseconds = 410
            stats.bars = (0 ..< 48).map { slot in
                EndpointStats.Bar(
                    milliseconds: 60 + 120 * abs(sin(Double(slot + index))), isDown: isDown && slot >= 44,
                    isSlow: slot % 11 == 4
                )
            }
            snapshot.endpointStats = (snapshot.endpointStats ?? [:]).merging([endpoint.id: stats]) { $1 }
        }
    }

    static var processes: [ProcessUsage] {
        [
            ProcessUsage(pid: 1, name: "Xcode", cpu: 19.3, memory: 3_100_000_000),
            ProcessUsage(pid: 2, name: "Safari", cpu: 9, memory: 1_800_000_000),
            ProcessUsage(pid: 3, name: "Slack", cpu: 7.2, memory: 1_200_000_000),
            ProcessUsage(pid: 4, name: "Mail", cpu: 5.1, memory: 900_000_000),
            ProcessUsage(pid: 5, name: "Music", cpu: 4.4, memory: 700_000_000),
            ProcessUsage(pid: 6, name: "Finder", cpu: 3.3, memory: 400_000_000),
            ProcessUsage(pid: 7, name: "Terminal", cpu: 2.2, memory: 300_000_000),
            ProcessUsage(pid: 8, name: "Notes", cpu: 1.1, memory: 200_000_000),
            ProcessUsage(pid: 9, name: "Preview", cpu: 0.9, memory: 150_000_000),
            ProcessUsage(pid: 10, name: "Photos", cpu: 0.7, memory: 120_000_000),
        ]
    }

    static var words: [WordOfDay] {
        [
            WordOfDay(day: "2026-11-04", word: "gleam", entry: DictionaryEntry(
                pronunciation: "ɡliːm", partOfSpeech: "noun",
                definition: "a faint or brief light, often one reflected from something"
            )),
            WordOfDay(day: "2026-11-03", word: "lantern", entry: DictionaryEntry(
                partOfSpeech: "noun",
                definition: "a lamp with a transparent case protecting the flame or electric bulb"
            )),
            WordOfDay(day: "2026-11-02", word: "glow", entry: DictionaryEntry(
                partOfSpeech: "noun", synonyms: ["radiance", "gleam", "shine"], example: "the glow of the embers."
            )),
            WordOfDay(
                day: "2026-11-01",
                word: "ember",
                entry: DictionaryEntry(definition: "a small piece of burning coal")
            ),
        ]
    }

    static var todos: WidgetSnapshot {
        func item(
            _ id: String, _ title: String, _ list: String, _ color: String,
            due: TimeInterval? = nil, flagged: Bool = false, priority: Int? = nil
        ) -> TodoItem {
            TodoItem(
                id: id, title: title, listName: list, listColor: color,
                due: due.map { sampleNow.addingTimeInterval($0) }, isFlagged: flagged, priority: priority
            )
        }
        let day: TimeInterval = 86400
        var snapshot = WidgetSnapshot(date: sampleNow)
        snapshot.todos = [
            item("1", "Send the invoice", "Work", "#3B82F6", due: -2 * day, priority: 1),
            item("2", "Review the pull request", "Work", "#3B82F6", due: 0, flagged: true),
            item("3", "Buy oat milk", "Home", "#22C55E", due: day),
            item("4", "Book the dentist", "Home", "#22C55E", due: 3 * day, priority: 5),
            item("5", "Renew the passport", "Personal", "#F59E0B", due: 12 * day),
            item("6", "Call the landlord", "Personal", "#F59E0B", priority: 9),
            item("7", "Plan the offsite", "Work", "#3B82F6"),
            item("8", "Water the plants", "Home", "#22C55E"),
        ]
        snapshot.todoSummary = WidgetTodoSummary(open: 8, done: 3)
        return snapshot
    }

    static var network: WidgetSnapshot {
        var snapshot = WidgetSnapshot(date: sampleNow)
        snapshot.network = NetworkSample(
            download: 4_200_000, upload: 312_000,
            interfaces: [NetworkSample.Interface(name: "en0", download: 4_200_000, upload: 312_000)],
            sessionReceived: 0, sessionSent: 0
        )
        snapshot.networkDetails = WidgetNetwork(
            interface: "en0", link: .wifi, localIP: "192.0.2.24", router: "192.0.2.1",
            today: NetworkDay(day: sampleNow, received: 3_100_000_000, sent: 420_000_000, peakDownload: 48_200_000),
            minute: WidgetRateHistory(
                download: samplePoints(count: 30, step: 2, base: 3_000_000, swing: 1_500_000),
                upload: samplePoints(count: 30, step: 2, base: 300_000, swing: 150_000, phase: 1)
            ),
            longer: WidgetRateHistory(
                download: samplePoints(count: 30, step: 10, base: 3_000_000, swing: 1_500_000),
                upload: samplePoints(count: 30, step: 10, base: 300_000, swing: 150_000, phase: 1)
            )
        )
        return snapshot
    }

    static var nowPlaying: WidgetSnapshot {
        var session = NowPlayingSession(
            track: NowPlayingTrack(
                title: "Northern Lights",
                artist: "Paper Satellites",
                album: "Static Bloom",
                duration: 240
            ),
            isPlaying: true,
            elapsed: 168,
            elapsedAt: sampleNow
        )
        session.appName = "Music"
        session.bundleID = "com.apple.Music"
        session.canGoNext = true
        session.canGoPrevious = true
        session.canSeek = true
        session.queue = [
            NowPlayingTrack(title: "Paper Kites", artist: "Low Tide Choir", duration: 221),
            NowPlayingTrack(title: "Glass Harbour", artist: "Mira Vale", duration: 245),
            NowPlayingTrack(title: "Slow Satellites", artist: "Paper Satellites", duration: 192),
            NowPlayingTrack(title: "Copper Rain", artist: "The Long Weekend", duration: 238),
            NowPlayingTrack(title: "Quiet Engines", artist: "Northfield", duration: 262),
            NowPlayingTrack(title: "Lanterns", artist: "Ada & the Owls", duration: 179),
        ]
        session.lyrics = [
            "We drew the map on a paper sky", "and followed every falling light",
            "the city hums a quiet tune", "under a borrowed silver moon",
            "hold on, the night is wide awake", "we've got the morning left to make",
            "so leave the porch light burning low", "and sing the only song we know",
        ]
        var snapshot = WidgetSnapshot(date: sampleNow)
        snapshot.nowPlaying = NowPlayingWidgetData(session: session, outputDevice: "MacBook Pro Speakers")
        return snapshot
    }
}
