import Foundation

/// A polling interval that relaxes while nothing happens: short while there is something to follow, long once
/// several polls in a row found nothing.
public struct PollBackoff: Equatable, Sendable {
    public let active: TimeInterval
    public let idle: TimeInterval
    /// Quiet polls in a row before the interval grows to `idle`.
    public let settleAfter: Int
    public private(set) var quietPolls = 0

    public init(active: TimeInterval = 2, idle: TimeInterval = 10, settleAfter: Int = 3) {
        self.active = active
        self.idle = idle
        self.settleAfter = settleAfter
    }

    /// The wait before the next poll.
    public var interval: TimeInterval {
        quietPolls >= settleAfter ? idle : active
    }

    /// Notes what a poll found. Anything found brings the short interval back at once.
    public mutating func record(foundSomething: Bool) {
        quietPolls = foundSomething ? 0 : min(quietPolls + 1, settleAfter)
    }

    public mutating func reset() {
        quietPolls = 0
    }
}

/// How far the system may move a timer to line it up with other wake-ups.
public enum TimerTolerance {
    /// 15% of the interval, never below a tenth of a second.
    public static func forInterval(_ interval: TimeInterval) -> TimeInterval {
        max(0.1, interval * 0.15)
    }

    /// For a timer set at a date: slack that grows with the wait, between a second and a minute.
    public static func forDeadline(in seconds: TimeInterval) -> TimeInterval {
        min(60, max(1, seconds * 0.1))
    }
}

/// Decides whether a widget snapshot is worth writing: not when only its timestamp moved, unless the file is old
/// enough that the widgets could take it for stale.
public struct SnapshotWriteGate: Sendable {
    private var last: WidgetSnapshot?
    private var lastWrite = Date.distantPast
    public let refreshAfter: TimeInterval

    public init(refreshAfter: TimeInterval = 900) {
        self.refreshAfter = refreshAfter
    }

    /// True when `snapshot` differs from the last written one in anything but its date, or when that one is old.
    public func isNeeded(_ snapshot: WidgetSnapshot, at now: Date = Date()) -> Bool {
        guard var previous = last else { return true }
        if now.timeIntervalSince(lastWrite) >= refreshAfter || now < lastWrite { return true }
        previous.date = snapshot.date
        return previous != snapshot
    }

    /// Call after the snapshot was written.
    public mutating func didWrite(_ snapshot: WidgetSnapshot, at now: Date = Date()) {
        last = snapshot
        lastWrite = now
    }
}
