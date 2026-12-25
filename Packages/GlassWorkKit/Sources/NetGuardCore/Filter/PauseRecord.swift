import Foundation

/// Monotonic time of this boot: it runs on during sleep and ignores changes of the wall clock.
public struct PauseClock: Sendable {
    /// Which boot `uptime` counts in; empty when unknown, and then no pause lasts.
    public let boot: String
    public let uptime: @Sendable () -> TimeInterval

    public init(boot: String, uptime: @escaping @Sendable () -> TimeInterval) {
        self.boot = boot
        self.uptime = uptime
    }

    public static let system = PauseClock(boot: bootSession()) {
        TimeInterval(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) / 1_000_000_000
    }

    private static func bootSession() -> String {
        var size = 0
        guard sysctlbyname("kern.bootsessionuuid", nil, &size, nil, 0) == 0, size > 1 else { return "" }
        var bytes = [UInt8](repeating: 0, count: size)
        guard sysctlbyname("kern.bootsessionuuid", &bytes, &size, nil, 0) == 0 else { return "" }
        return String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
    }
}

/// What the filter remembers about the pause it started, stored beside the snapshot. It keeps a pause from
/// outlasting the requested time when the wall clock is set back, and an ended one from starting again.
public struct PauseRecord: Codable, Equatable, Sendable {
    public let until: Date
    public let boot: String
    /// `PauseClock.uptime` at which the requested duration has passed.
    public let deadline: TimeInterval
    public var ended: Bool

    /// The end the app sends again may have lost fractions of a second on its way through storage.
    func belongs(to end: Date) -> Bool {
        abs(until.timeIntervalSince(end)) < 1
    }

    /// Status queries use both clocks too, even if the periodic expiry tick has not run yet.
    public func activeEnd(now: Date = Date(), clock: PauseClock = .system) -> Date? {
        isOver(now: now, clock: clock) ? nil : until
    }

    /// Remaining monotonic budget, independent of a rolled-back wall clock.
    public func remaining(now: Date = Date(), clock: PauseClock = .system) -> TimeInterval? {
        guard !isOver(now: now, clock: clock) else { return nil }
        return max(0, deadline - clock.uptime())
    }

    func isOver(now: Date, clock: PauseClock) -> Bool {
        ended || boot.isEmpty || boot != clock.boot || now >= until || clock.uptime() >= deadline
    }
}
