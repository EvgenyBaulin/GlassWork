import Foundation

/// What the Network widget keeps between readings: today's traffic and the connection's details.
struct NetworkWidgetTracker {
    private static let saveInterval: TimeInterval = 30

    var day = NetworkDay()
    private var lastTotals: (received: UInt64, sent: UInt64) = (0, 0)
    private var log: NetworkDayLog?
    private var lastSaved = Date.distantPast
    var details: (read: Date, details: NetworkDetailsReader.Details)?
    var trafficMeter = ProcessTrafficMeter()
    /// The busiest apps at the last read of `nettop`.
    var apps: (read: Date, apps: [AppTraffic])?

    /// Picks up what an earlier run of the app counted today, and keeps saving from now on.
    mutating func keep(in log: NetworkDayLog, at date: Date) {
        self.log = log
        day = log.load(at: date)
        lastSaved = date
    }

    mutating func record(_ sample: NetworkSample, at date: Date) {
        day.record(sample, previous: lastTotals, at: date)
        lastTotals = (sample.sessionReceived, sample.sessionSent)
        if let log, abs(date.timeIntervalSince(lastSaved)) >= Self.saveInterval {
            log.save(day)
            lastSaved = date
        }
    }
}

public extension SystemMonitor {
    /// Keeps today's network totals in `log`, starting from what it already holds for today.
    func keepNetworkDay(in log: NetworkDayLog, at date: Date = Date()) {
        networkTracker.keep(in: log, at: date)
    }
}

extension SystemMonitor {
    /// A list older than this is not shown: the widget that asked for it went away, or the reads stopped.
    static let networkAppsLifetime: TimeInterval = 180
    /// `nettop` waits five seconds for its sample but costs little; a widget refreshes about once a minute, so a
    /// read a minute is all it can show. The read rides on the loop's other wake-ups.
    static let networkAppsInterval: TimeInterval = 60

    /// Reads which apps use the network, while a Network widget asks for it and the last read is old enough.
    func readNetworkApps(at date: Date) {
        guard demand.networkApps,
              date.timeIntervalSince(lastNetworkApps) >= Self.networkAppsInterval || date < lastNetworkApps
        else { return }
        lastNetworkApps = date
        Task {
            guard let traffic = await ProcessTrafficReader.read() else { return }
            recordTraffic(traffic, at: Date())
        }
    }

    /// Turns a read of `nettop` into the busiest apps. The first read only sets the totals to compare with.
    func recordTraffic(_ traffic: [ProcessTraffic], at date: Date, table: any ProcessTable = KernelProcessTable()) {
        guard let rates = networkTracker.trafficMeter.measure(traffic, at: date) else { return }
        let busy = rates.filter { $0.total > 0 }
        let names = ProcessTrafficOwners.names(for: busy.map(\.pid), apps: apps.running, table: table)
        networkTracker.apps = (date, AppTraffic.top(busy) { names[$0.pid] ?? $0.name })
    }

    /// The interface and router are read at most every 30 seconds: they change only when the connection does.
    func widgetNetwork(at date: Date) -> WidgetNetwork {
        if networkTracker.details.map({ date.timeIntervalSince($0.read) >= 30 || date < $0.read }) ?? true {
            networkTracker.details = (date, NetworkDetailsReader.read())
        }
        let details = networkTracker.details?.details ?? NetworkDetailsReader.Details()
        func history(_ range: TieredHistory.Range, seconds: TimeInterval) -> WidgetRateHistory {
            let since = date.addingTimeInterval(-seconds)
            func points(_ metric: Metric) -> [History<Double>.Point] {
                (histories[metric]?.points(in: range, now: date) ?? []).filter { $0.date >= since }
            }
            return WidgetRateHistory(download: points(.download), upload: points(.upload))
        }
        return WidgetNetwork(
            interface: details.interface ?? network?.interfaces.first?.name,
            link: details.link,
            localIP: NetworkReader.localAddress(of: details.interface),
            router: details.router,
            today: networkTracker.day.current(at: date),
            minute: history(.minute, seconds: 60),
            longer: history(.hour, seconds: 300),
            apps: networkTracker.apps.flatMap { read in
                abs(date.timeIntervalSince(read.read)) <= Self.networkAppsLifetime ? read.apps : nil
            }
        )
    }

    func diskHistory(_ range: TieredHistory.Range, seconds: TimeInterval, at date: Date) -> WidgetDiskHistory {
        let since = date.addingTimeInterval(-seconds)
        func points(_ metric: Metric) -> [History<Double>.Point] {
            (histories[metric]?.points(in: range, now: date) ?? []).filter { $0.date >= since }
        }
        return WidgetDiskHistory(read: points(.diskRead), write: points(.diskWrite))
    }
}
