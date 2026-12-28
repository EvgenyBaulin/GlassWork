import Foundation

public enum AppLoadPeriod: Int, Codable, CaseIterable, Sendable {
    case minute = 60, fiveMinutes = 300, thirtyMinutes = 1800, hour = 3600
    case twelveHours = 43200, day = 86400
}

public struct AppLoadResult: Sendable {
    public var apps: [AppUsage]
    public var coveredSeconds: TimeInterval
}

/// CPU seconds, never percentages of percentages. The last hour keeps every read as it came (one entry per read
/// interval), so periods up to an hour are exact apart from the oldest read the window cuts; the day keeps half-hour
/// buckets. A query uses only one of them. A partly covered read or bucket assumes uniform use within it.
public struct AppLoadHistory: Sendable {
    private struct Entry: Sendable {
        var key: UInt32
        var seconds: Float
    }

    private struct Bucket: Sendable {
        var index: Int
        var start: Double
        var end: Double
        var entries: [Entry] = []
    }

    private var reads: [Bucket] = []
    private var halves: [Bucket] = []
    private var apps: [UInt32: AppUsage] = [:]
    private var keys: [String: UInt32] = [:]
    private var nextKey: UInt32 = 0
    private var lastEnd: Double?
    private var startedAt: Double?
    private var lastPruneMinute: Int?

    public init() {}

    /// `seconds` is the exact interval used to derive each app's CPU share from kernel counter deltas.
    /// A missing interval (first read or resume) establishes a baseline without importing lifetime CPU time.
    public mutating func record(_ readings: [AppUsage], seconds: TimeInterval?, at date: Date) {
        let end = date.timeIntervalSince1970
        defer {
            let minute = Int(floor(end / 60))
            if lastPruneMinute != minute {
                prune(at: end)
                lastPruneMinute = minute
            }
        }
        guard let seconds, seconds > 0, seconds <= AppUsageReader.longestGap,
              lastEnd.map({ end > $0 }) ?? true else { return }
        let start = max(end - seconds, lastEnd ?? end - seconds)
        guard end > start else { return }
        if startedAt == nil { startedAt = start }
        lastEnd = end
        var entries: [Entry] = []
        for app in readings where app.cpu.isFinite && app.cpu > 0 {
            let key: UInt32
            if let existing = keys[app.id] {
                key = existing
            } else {
                key = nextKey
                nextKey &+= 1
                keys[app.id] = key
            }
            apps[key] = app
            entries.append(Entry(key: key, seconds: Float(app.cpu / 100 * (end - start))))
        }
        if !entries.isEmpty { reads.append(Bucket(index: reads.count, start: start, end: end, entries: entries)) }
        Self.add(entries, start: start, end: end, step: 1800, to: &halves)
    }

    private static func add(_ entries: [Entry], start: Double, end: Double, step: Int, to buckets: inout [Bucket]) {
        var cursor = start
        while cursor < end {
            let index = Int(floor(cursor / Double(step)))
            let finish = min(end, Double((index + 1) * step))
            if buckets.last?.index != index {
                buckets.append(Bucket(index: index, start: cursor, end: finish))
            }
            let last = buckets.count - 1
            buckets[last].end = finish
            let fraction = Float((finish - cursor) / (end - start))
            for entry in entries {
                let amount = entry.seconds * fraction
                guard amount > 0 else { continue }
                if let position = buckets[last].entries.firstIndex(where: { $0.key == entry.key }) {
                    buckets[last].entries[position].seconds += amount
                } else {
                    buckets[last].entries.append(Entry(key: entry.key, seconds: amount))
                }
            }
            cursor = finish
        }
    }

    private mutating func prune(at end: Double) {
        reads.removeAll { $0.end <= end - 3600 }
        halves.removeAll { $0.end <= end - 86400 }
        let retained = Set((reads + halves).flatMap { $0.entries.map(\.key) })
        apps = apps.filter { retained.contains($0.key) }
        keys = keys.filter { retained.contains($0.value) }
    }

    public func result(over period: AppLoadPeriod, at date: Date) -> AppLoadResult {
        let end = date.timeIntervalSince1970
        let start = end - Double(period.rawValue)
        let buckets = period.rawValue <= 3600 ? reads : halves
        var sums: [UInt32: Double] = [:]
        for bucket in buckets {
            let overlap = max(0, min(end, bucket.end) - max(start, bucket.start))
            guard overlap > 0 else { continue }
            let fraction = overlap / (bucket.end - bucket.start)
            for entry in bucket.entries {
                sums[entry.key, default: 0] += Double(entry.seconds) * fraction
            }
        }
        // Wall-clock coverage includes pauses as idle time, but never time before the first counter baseline.
        let oldest = startedAt ?? end
        let covered = max(0, end - max(start, oldest))
        let rows = sums.compactMap { key, seconds -> AppUsage? in
            guard var app = apps[key], seconds > 0, covered > 0 else { return nil }
            app.cpu = seconds / covered * 100
            return app
        }.sorted(by: .cpu)
        return AppLoadResult(apps: rows, coveredSeconds: covered)
    }

    /// Payload size, excluding collection capacity and app labels. Useful for guarding retention in tests.
    var entryCount: Int {
        (reads + halves).reduce(0) { $0 + $1.entries.count }
    }

    var bucketCount: Int { reads.count + halves.count }
    var appCount: Int { apps.count }
}
