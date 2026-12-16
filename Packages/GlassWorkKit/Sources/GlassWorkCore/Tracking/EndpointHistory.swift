import Foundation

/// One half hour of checks of one endpoint.
public struct EndpointBucket: Codable, Sendable, Equatable {
    public var start: Date
    public var checks = 0
    public var upCount = 0
    /// Response times in ms of the checks that got an answer, capped so a week stays small.
    public var samples: [Int] = []

    static let sampleLimit = 40
}

/// What a widget shows about one endpoint beyond its latest checks.
public struct EndpointStats: Codable, Sendable, Equatable {
    public struct Bar: Codable, Sendable, Equatable {
        /// Average response time of the half hour; nil when nothing was checked.
        public var milliseconds: Double?
        public var isDown: Bool
        /// A spike: the slowest answer was far above the usual.
        public var isSlow: Bool
    }

    /// When the endpoint last changed between up and down, as far as known.
    public var since: Date?
    public var isUp: Bool?
    public var uptimeDay: Double?
    public var uptimeWeek: Double?
    public var averageMilliseconds: Double?
    public var p95Milliseconds: Double?
    /// The last 24 hours, oldest first, one bar per half hour.
    public var bars: [Bar] = []
}

/// Checks of one endpoint over the last week, in half-hour buckets, so uptime and percentiles survive a restart.
public struct EndpointHistory: Codable, Sendable, Equatable {
    public static let bucketLength: TimeInterval = 1800
    public static let retention: TimeInterval = 7 * 86400
    static let dayBuckets = 48

    public var buckets: [EndpointBucket] = []
    public var since: Date?
    public var lastWasUp: Bool?

    public init() {}

    public mutating func record(_ check: EndpointCheck, isUp: Bool) {
        let start = Date(
            timeIntervalSinceReferenceDate: (check.date.timeIntervalSinceReferenceDate / Self.bucketLength)
                .rounded(.down) * Self.bucketLength
        )
        if buckets.last?.start != start {
            buckets.append(EndpointBucket(start: start))
        }
        let last = buckets.count - 1
        buckets[last].checks += 1
        if isUp {
            buckets[last].upCount += 1
        }
        if let milliseconds = check.milliseconds, buckets[last].samples.count < EndpointBucket.sampleLimit {
            buckets[last].samples.append(Int(milliseconds.rounded()))
        }
        if lastWasUp != isUp {
            lastWasUp = isUp
            since = check.date
        }
        let cutoff = check.date.addingTimeInterval(-Self.retention)
        buckets.removeAll { $0.start < cutoff }
    }

    public func stats(at now: Date) -> EndpointStats {
        var stats = EndpointStats()
        stats.since = since
        stats.isUp = lastWasUp
        let dayStart = now.addingTimeInterval(-86400)
        let day = buckets.filter { $0.start >= dayStart }
        stats.uptimeDay = Self.uptime(day)
        stats.uptimeWeek = Self.uptime(buckets)
        let samples = day.flatMap(\.samples).sorted()
        if !samples.isEmpty {
            stats.averageMilliseconds = Double(samples.reduce(0, +)) / Double(samples.count)
            stats.p95Milliseconds = Double(samples[min(samples.count - 1, Int(Double(samples.count) * 0.95))])
        }
        let usual = stats.averageMilliseconds ?? 0
        let firstStart = Date(
            timeIntervalSinceReferenceDate: (now.timeIntervalSinceReferenceDate / Self.bucketLength).rounded(.down)
                * Self.bucketLength
        ).addingTimeInterval(-Self.bucketLength * Double(Self.dayBuckets - 1))
        let byStart = Dictionary(buckets.map { ($0.start, $0) }, uniquingKeysWith: { $1 })
        stats.bars = (0 ..< Self.dayBuckets).map { index in
            guard let bucket = byStart[firstStart.addingTimeInterval(Self.bucketLength * Double(index))],
                  bucket.checks > 0
            else { return EndpointStats.Bar(milliseconds: nil, isDown: false, isSlow: false) }
            let total = bucket.samples.reduce(0, +)
            let average = bucket.samples.isEmpty ? nil : Double(total) / Double(bucket.samples.count)
            let slowest = Double(bucket.samples.max() ?? 0)
            return EndpointStats.Bar(
                milliseconds: average,
                isDown: bucket.upCount == 0,
                isSlow: usual > 0 && slowest > usual * 2
            )
        }
        return stats
    }

    private static func uptime(_ buckets: [EndpointBucket]) -> Double? {
        let checks = buckets.reduce(0) { $0 + $1.checks }
        guard checks > 0 else { return nil }
        return Double(buckets.reduce(0) { $0 + $1.upCount }) / Double(checks)
    }
}
