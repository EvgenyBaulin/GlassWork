import Foundation
import SystemConfiguration

/// Download and upload over a stretch of time, for the mirrored graph.
public struct WidgetRateHistory: Codable, Sendable, Equatable {
    public var download: [History<Double>.Point]
    public var upload: [History<Double>.Point]

    public init(download: [History<Double>.Point] = [], upload: [History<Double>.Point] = []) {
        self.download = download
        self.upload = upload
    }
}

/// What the Network widget shows beyond the current speeds. Every field is optional or defaulted so a snapshot
/// written by an earlier version still decodes.
public struct WidgetNetwork: Codable, Sendable, Equatable {
    public enum Link: String, Codable, Sendable {
        case wifi, ethernet, other
    }

    /// The interface traffic goes over, such as `en0`.
    public var interface: String?
    public var link: Link?
    public var localIP: String?
    /// Address of the default gateway on that interface.
    public var router: String?
    /// Traffic since midnight, as far as the app has seen it.
    public var today = NetworkDay()
    /// The last minute, sampled finely.
    public var minute = WidgetRateHistory()
    /// The last five minutes, averaged.
    public var longer = WidgetRateHistory()
    /// Whether Settings asks for bits instead of bytes. Filled by the app; nil reads as bytes.
    public var usesBits: Bool?
    /// The apps moving the most data now, busiest first. Nil until two reads could be compared; empty when nothing
    /// moved.
    public var apps: [AppTraffic]?

    public init(
        interface: String? = nil, link: Link? = nil, localIP: String? = nil, router: String? = nil,
        today: NetworkDay = NetworkDay(), minute: WidgetRateHistory = WidgetRateHistory(),
        longer: WidgetRateHistory = WidgetRateHistory(), apps: [AppTraffic]? = nil
    ) {
        self.interface = interface
        self.link = link
        self.localIP = localIP
        self.router = router
        self.today = today
        self.minute = minute
        self.longer = longer
        self.apps = apps
    }
}

/// Bytes moved and the fastest download of one calendar day.
public struct NetworkDay: Codable, Sendable, Equatable {
    public var day: Date?
    public var received: UInt64 = 0
    public var sent: UInt64 = 0
    /// Bytes per second.
    public var peakDownload: Double = 0

    public init(day: Date? = nil, received: UInt64 = 0, sent: UInt64 = 0, peakDownload: Double = 0) {
        self.day = day
        self.received = received
        self.sent = sent
        self.peakDownload = peakDownload
    }

    /// The day's counters as they stand at `date`: this day's own, or nothing for a day that has not begun.
    /// A clock that moved back keeps the later day, so what was counted is not thrown away.
    public func current(at date: Date, calendar: Calendar = .current) -> NetworkDay {
        let start = calendar.startOfDay(for: date)
        guard let day, day >= start else { return NetworkDay() }
        return self
    }

    /// Adds one sample. `sample` carries running session totals, so what is new is the difference from the
    /// previous call, which stays right when readings are far apart. A new day starts from zero; a clock that
    /// moves back keeps counting into the day already begun.
    public mutating func record(
        _ sample: NetworkSample, previous: (received: UInt64, sent: UInt64), at date: Date,
        calendar: Calendar = .current
    ) {
        let start = calendar.startOfDay(for: date)
        if day.map({ start > $0 }) ?? true {
            self = NetworkDay(day: start)
        }
        received += sample.sessionReceived >= previous.received ? sample.sessionReceived - previous.received : 0
        sent += sample.sessionSent >= previous.sent ? sample.sessionSent - previous.sent : 0
        peakDownload = max(peakDownload, sample.download)
    }
}

/// The day's counters in a small JSON file, so a restart of the app on the same day does not lose them.
public struct NetworkDayLog: Sendable {
    public let url: URL

    public static var defaultURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "GlassWork/NetworkToday.json")
    }

    public init(url: URL = NetworkDayLog.defaultURL) {
        self.url = url
    }

    /// What was saved for `date`'s day; nothing from another day.
    public func load(at date: Date, calendar: Calendar = .current) -> NetworkDay {
        let saved = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(NetworkDay.self, from: $0) }
        return saved?.current(at: date, calendar: calendar) ?? NetworkDay()
    }

    public func save(_ day: NetworkDay) {
        guard let data = try? JSONEncoder().encode(day) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }
}

/// Which interface carries traffic and the addresses on it. Thin reader over System Configuration.
public enum NetworkDetailsReader {
    public struct Details: Sendable, Equatable {
        public var interface: String?
        public var link: WidgetNetwork.Link?
        public var router: String?
    }

    public static func read() -> Details {
        let inventory = PrimaryNetworkReader.read()
        guard let found = PrimaryNetworkParser.physical(primary: inventory.primary, services: inventory.services) else {
            return Details()
        }
        let link: WidgetNetwork.Link = switch found.kind {
        case .wifi: .wifi
        case .ethernet: .ethernet
        case .other: .other
        }
        return Details(interface: found.name, link: link, router: router(of: found.name))
    }

    /// The gateway the system routes through on an interface.
    public static func router(of interface: String) -> String? {
        guard let store = SCDynamicStoreCreate(nil, "GlassWork" as CFString, nil, nil) else { return nil }
        let value = SCDynamicStoreCopyValue(store, "State:/Network/Interface/\(interface)/IPv4" as CFString)
        return (value as? [String: Any])?["Router"] as? String
    }
}
