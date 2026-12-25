import Foundation
@testable import GlassWorkCore
@testable import GlassWorkUI

/// What each module's menu bar item shows for the gallery. The switch has no `default`, so a new module stops the
/// build until it has a sample here (or is named as Dock-only).
@MainActor
enum MenuBarSamples {
    private static let now = Coverage.now
    private static let history = [0.25, 0.32, 0.28, 0.46, 0.41, 0.64, 0.52, 0.72, 0.58, 0.67, 0.49, 0.61]

    /// System readings, as the monitor would have them.
    private static func monitor() -> SystemMonitor {
        let monitor = Coverage.monitor()
        var reading = Sampler.Reading()
        reading.date = now
        reading.cpu = CPUSample(total: 0.42, user: 0.3, system: 0.12, idle: 0.58, cores: [0.5, 0.4, 0.3, 0.2])
        reading.memory = MemorySample(
            total: 16_000_000_000, app: 7_000_000_000, wired: 2_000_000_000, compressed: 1_000_000_000,
            cached: 3_000_000_000, free: 3_000_000_000, swapUsed: 500_000_000, swapTotal: 2_000_000_000,
            pressure: .normal
        )
        reading.network = NetworkSample(
            download: 2_400_000, upload: 310_000,
            interfaces: [.init(name: "en0", download: 2_400_000, upload: 310_000)],
            sessionReceived: 1_000_000, sessionSent: 500_000
        )
        reading.diskActivity = DiskActivity(read: 3_500_000, write: 900_000)
        reading.volumes = [volume]
        reading.battery = BatterySample(charge: 0.82, isCharging: false, isOnAC: false, minutesRemaining: 214)
        reading.gpus = [GPUSample(name: "Apple GPU", device: 0.37, memoryInUse: 900_000_000)]
        reading.sensors = SensorSample(
            readings: [SensorReading(key: "Tp01", group: .cpuPerformance, celsius: 58)],
            fans: [FanReading(id: 0, rpm: 2300, minimum: 1200, maximum: 6000)]
        )
        monitor.apply(reading, at: now)
        return monitor
    }

    private static let volume = DiskVolume(
        name: "Macintosh HD", path: "/", total: 500_000_000_000, free: 182_000_000_000,
        isInternal: true, isEjectable: false
    )

    private static let drive = DiskVolume(
        name: "Backup", path: "/Volumes/Backup", total: 1_000_000_000_000, free: 400_000_000_000,
        isInternal: false, isEjectable: true
    )

    // Nil for a module that lives only in the Dock.
    // One exhaustive table: splitting it would need a `default`, which is what it exists to avoid.
    // swiftlint:disable:next function_body_length
    static func content(for module: ModuleID) async -> ItemContent? {
        switch module {
        case .overview, .cpu, .memory, .disk, .network, .battery, .gpu, .sensors, .fans:
            var item = ItemContent.content(module, monitor: monitor(), style: .compact)
            if item.metric != nil { item.values = history.map { scaled($0, to: item.domain) } }
            return item
        case .updates:
            return ItemContent.updates(count: 3, checked: now, now: now)
        case .aiUsage:
            let windows = [
                AIWindow(kind: .fiveHour, used: 0.42, resetsAt: now.addingTimeInterval(3600)),
                AIWindow(kind: .week, used: 0.17, resetsAt: now.addingTimeInterval(86400)),
            ]
            // The item writes only the peak, so which tool it came from does not show.
            let usage = AIToolUsage(tool: AITool.allCases[0], windows: windows)
            return ItemContent.aiUsage(AIUsageReading(tools: [usage], readAt: now), at: now)
        case .git, .devServers, .docker, .ping, .vpn, .wifi:
            return developer(module)
        case .uptime:
            return ItemContent.uptime(since: now.addingTimeInterval(-273_600), now: now, options: [:])
        case .calendar, .endsIn:
            let call = AgendaEvent(
                id: "review", title: "Design review", start: now.addingTimeInterval(-600),
                end: now.addingTimeInterval(1500)
            )
            return module == .calendar
                ? ItemContent.calendar([call], at: now, options: [:])
                : ItemContent.endsIn([call], at: now, options: [:])
        case .todos:
            return ItemContent.todos(AgendaStore(), at: now, options: [:])
        case .worldClocks:
            let cities = [WorldCity(name: "London", timeZone: "Europe/London")]
            return ItemContent.worldClocks(cities, at: now, options: [:])
        case .timers:
            let timer = CountdownTimer(title: "Tea", duration: 400, start: now.addingTimeInterval(-100))
            return ItemContent.timers([timer], at: now, options: [:])
        case .keepAwake:
            return ItemContent.keepAwake(monitor().everyday)
        case .nowPlaying:
            let store = NowPlayingStore()
            let track = NowPlayingTrack(title: "Northern Lights", artist: "Paper Satellites", duration: 240)
            store.apply(.session(NowPlayingSession(track: track, isPlaying: true, elapsed: 60, elapsedAt: now)))
            return ItemContent.nowPlaying(store, options: [:], at: now)
        case .notes:
            return ItemContent.notes("Buy milk and call the bank")
        case .countdown:
            var item = ItemContent(figure: loc("\(12) d"), template: "888 d")
            item.glyph = .progress(0.6)
            return item
        case .stopwatch:
            return ItemContent(figure: "01:23:45", template: "88:88:88")
        case .date:
            let text = DateItemText(options: [:])
            return ItemContent(figure: text.text(for: now), template: "Wed, 28 Sep")
        case .shelf:
            return ItemContent.shelf(monitor().shelf)
        case .colours:
            let store = monitor().everyday
            store.update { $0.colors = ["#6B5BB5"] }
            return ItemContent.colours(store, at: now)
        case .appearance:
            return ItemContent.content(module, monitor: Coverage.monitor(), style: .compact)
        case .deviceBatteries:
            let mouse = DeviceBattery(name: "Mouse", kind: .mouse, charge: 0.6)
            return ItemContent.deviceBatteries([mouse], options: [:])
        case .eject:
            return ItemContent.eject([drive], ejecting: [], failures: [:], options: [:])
        case .sunMoon:
            let place = WeatherPlace(id: 1, name: "Lisbon", country: "Portugal", latitude: 38.7, longitude: -9.1)
            return ItemContent.sunMoon(place, zone: .gmt, at: now, options: [:])
        case .clipboard:
            return ItemContent.clipboard(clipboardStore())
        case .weather:
            return ItemContent.weather(weatherStore())
        case .rates:
            return await ItemContent.rates(ratesStore())
        case .sound, .micCamera, .counter, .breathe, .screenTime, .qrCode, .generator, .textTools, .shortcuts,
             .calculator, .emoji, .dictionary, .converter, .github, .endpoints, .simulators, .timestamp,
             .photoFrame, .mirror:
            return nil
        }
    }

    private static func scaled(_ share: Double, to domain: ClosedRange<Double>?) -> Double {
        let range = domain ?? 0 ... 1
        return range.lowerBound + share * (range.upperBound - range.lowerBound)
    }

    private static func developer(_ module: ModuleID) -> ItemContent {
        switch module {
        case .git:
            var status = GitStatus()
            status.branch = "main"
            status.changed = 3
            status.ahead = 1
            return ItemContent.git(
                .repositories([GitRepository(path: "/Users/me/pocket-api", status: status)]), selected: nil
            )
        case .devServers:
            let servers = [
                DevServer(port: 5173, pid: 17, process: "node", tool: "vite", project: "pocket-api", kind: .web),
                DevServer(port: 8080, pid: 18, process: "api", project: "pocket-api", kind: .web),
            ]
            return ItemContent.devServers(.servers(servers))
        case .docker:
            let containers = [true, true, false].enumerated().map { index, isRunning in
                DockerContainer(
                    id: "\(index)", name: "api-\(index)", image: "api", status: "Up", isRunning: isRunning, ports: []
                )
            }
            return ItemContent.docker(.containers(containers, context: nil))
        case .ping:
            var log = PingLog()
            for (index, value) in [14.0, 16, 15, 46, 19, 18].enumerated() {
                log.append(.reply(milliseconds: value), at: now.addingTimeInterval(Double(index - 6) * 30))
            }
            return ItemContent.ping(log)
        case .vpn:
            let service = VPNService(id: "office", name: "Office VPN", kind: "IPSec", status: .connected)
            return ItemContent.vpn(VPNReading(services: [service], tunnels: []))
        default:
            let link = WiFiLink(
                rssi: -50, noise: -90, transmitRate: 800, channel: 36, bandCode: 2, widthCode: 3, phyCode: 6
            )
            return ItemContent.wifi(.connected(link), signal: [-62, -58, -55, -51, -50, -52, -50])
        }
    }
}
