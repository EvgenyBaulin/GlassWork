import Foundation

/// What the Network widget keeps between readings: today's traffic and the connection's details.
struct NetworkWidgetTracker {
    private static let saveInterval: TimeInterval = 30

    var day = NetworkDay()
    private var lastTotals: (received: UInt64, sent: UInt64) = (0, 0)
    private var log: NetworkDayLog?
    private var lastSaved = Date.distantPast
    var details: (read: Date, details: NetworkDetailsReader.Details)?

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
            longer: history(.hour, seconds: 300)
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
