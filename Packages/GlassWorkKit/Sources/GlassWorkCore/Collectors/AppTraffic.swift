import Foundation

/// Bytes one process has moved since it started, as `nettop` reports them.
public struct ProcessTraffic: Sendable, Equatable {
    public var pid: Int32
    /// The name `nettop` prints, cut to 15 characters by the system.
    public var name: String
    public var received: UInt64
    public var sent: UInt64

    public init(pid: Int32, name: String, received: UInt64, sent: UInt64) {
        self.pid = pid
        self.name = name
        self.received = received
        self.sent = sent
    }
}

/// How fast one process moved data between two reads, in bytes per second.
public struct ProcessRate: Sendable, Equatable {
    public var pid: Int32
    public var name: String
    public var received: Double
    public var sent: Double

    public init(pid: Int32, name: String, received: Double, sent: Double) {
        self.pid = pid
        self.name = name
        self.received = received
        self.sent = sent
    }

    public var total: Double { received + sent }
}

/// One row of "Using the network now": an app and its share of all traffic.
public struct AppTraffic: Codable, Sendable, Equatable {
    public var name: String
    /// Bytes per second, both directions together.
    public var rate: Double
    /// Part of all traffic on the Mac, 0 to 1.
    public var share: Double

    public init(name: String, rate: Double, share: Double) {
        self.name = name
        self.rate = rate
        self.share = share
    }

    /// The busiest apps first. Processes with the same owner add up; `owner` names the app a process belongs to.
    /// Shares are of everything that moved, so the rows can add up to less than the whole.
    public static func top(
        _ rates: [ProcessRate], limit: Int = 3, owner: (ProcessRate) -> String
    ) -> [AppTraffic] {
        let total = rates.map(\.total).reduce(0, +)
        guard total > 0 else { return [] }
        var sums: [String: Double] = [:]
        for rate in rates where rate.total > 0 {
            sums[owner(rate), default: 0] += rate.total
        }
        return sums
            .sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
            .prefix(limit)
            .map { AppTraffic(name: $0.key, rate: $0.value, share: $0.value / total) }
    }
}

/// Reads `nettop -P -x -J bytes_in,bytes_out` output: a header, then `name.pid,bytes_in,bytes_out,` per process.
public enum ProcessTrafficParser {
    public static func parse(_ text: String) -> [ProcessTraffic] {
        text.split(whereSeparator: \.isNewline).compactMap { line in
            // The two numbers are the last fields before the closing comma; a name may hold commas of its own.
            var fields = line.split(separator: ",", omittingEmptySubsequences: false)
            if fields.last?.isEmpty == true { fields.removeLast() }
            guard fields.count >= 3,
                  let received = UInt64(fields[fields.count - 2].trimmingCharacters(in: .whitespaces)),
                  let sent = UInt64(fields[fields.count - 1].trimmingCharacters(in: .whitespaces))
            else { return nil }
            // The name may hold dots of its own ("2.1.331.4180"), so the process ID is after the last one.
            let label = fields.dropLast(2).joined(separator: ",")
            guard let dot = label.lastIndex(of: "."), let pid = Int32(label[label.index(after: dot)...]), pid > 0
            else { return nil }
            let name = String(label[..<dot])
            return ProcessTraffic(pid: pid, name: name.isEmpty ? "\(pid)" : name, received: received, sent: sent)
        }
    }
}

/// Turns running totals into speeds by comparing each read with the one before.
public struct ProcessTrafficMeter: Sendable {
    /// Past this the Mac has probably slept, and an average over the gap would mean nothing.
    public static let longestGap: TimeInterval = 180

    private var previous: [Int32: ProcessTraffic] = [:]
    private var previousDate: Date?

    public init() {}

    /// Speeds since the last read, or nil when there is nothing to compare with yet. A process that started since
    /// the last read is left out once: its totals cover an unknown stretch of time. A process ID that was reused
    /// shows as totals going down, and is left out the same way.
    public mutating func measure(_ traffic: [ProcessTraffic], at date: Date) -> [ProcessRate]? {
        defer {
            previous = Dictionary(traffic.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })
            previousDate = date
        }
        guard let previousDate else { return nil }
        let seconds = date.timeIntervalSince(previousDate)
        guard seconds > 0, seconds <= Self.longestGap else { return nil }
        return traffic.compactMap { process in
            guard let before = previous[process.pid], before.name == process.name,
                  process.received >= before.received, process.sent >= before.sent
            else { return nil }
            return ProcessRate(
                pid: process.pid,
                name: process.name,
                received: Double(process.received - before.received) / seconds,
                sent: Double(process.sent - before.sent) / seconds
            )
        }
    }
}

/// Runs `nettop` once. It prints after its first five-second sample, so the read takes that long but costs little.
public enum ProcessTrafficReader {
    private static let tool = "/usr/bin/nettop"

    public static func read(using runner: ProcessRunning = ProcessRunner()) async -> [ProcessTraffic]? {
        guard let output = try? await runner.run(
            tool, arguments: ["-P", "-L", "1", "-x", "-J", "bytes_in,bytes_out"], timeout: 15
        ), output.status == 0 else { return nil }
        return ProcessTrafficParser.parse(output.stdout)
    }
}

/// Names the app each process works for, the way the app list groups helpers: a browser's network service counts
/// as the browser. A process that belongs to no app goes by its executable's name, which `nettop` cuts short.
public enum ProcessTrafficOwners {
    /// A chain of parents is never this long, and a loop in stale data must end.
    private static let maxDepth = 32

    public static func names(for pids: [Int32], apps: [RunningAppInfo], table: any ProcessTable) -> [Int32: String] {
        var facts: [Int32: ProcessFacts] = [:]
        // Processes whose parents were followed already. A process first seen as another's responsible one is in
        // `facts` without its parents, so it is walked again when the chain reaches it.
        var walked: Set<Int32> = []
        func learn(_ pid: Int32) {
            var current = pid
            for _ in 0 ..< maxDepth {
                guard current > 1, walked.insert(current).inserted else { return }
                let fact = facts[current] ?? table.facts(of: current)
                facts[current] = fact
                if fact.responsible != current, facts[fact.responsible] == nil {
                    facts[fact.responsible] = table.facts(of: fact.responsible)
                }
                current = fact.parent
            }
        }
        pids.forEach(learn)
        let owners = AppUsageGrouping.owners(of: pids, facts: facts, apps: apps)
        let appNames = Dictionary(apps.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        var names: [Int32: String] = [:]
        for pid in pids {
            if let owner = owners[pid], let name = appNames[owner] {
                names[pid] = name
            } else if let path = facts[pid]?.path, !path.isEmpty {
                names[pid] = URL(filePath: path).lastPathComponent
            }
        }
        return names
    }
}
