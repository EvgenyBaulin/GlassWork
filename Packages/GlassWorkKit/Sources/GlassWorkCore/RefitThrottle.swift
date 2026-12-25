import Foundation

/// At most one refit per `minGap`. A request that comes too soon is put off, not dropped: exactly one refit is
/// waiting at any time, and only `request` schedules one, so a refit cannot bring about the next.
public struct RefitThrottle: Sendable {
    public let minGap: TimeInterval
    /// How long the menu bar is left to settle before a refit.
    public let settle: TimeInterval
    private var lastRefit = Date.distantPast
    private var isWaiting = false

    public init(minGap: TimeInterval = 10, settle: TimeInterval = 1) {
        self.minGap = minGap
        self.settle = settle
    }

    /// How long to wait before refitting, or nil when a refit is already waiting and will cover this request.
    public mutating func request(at now: Date) -> TimeInterval? {
        guard !isWaiting else { return nil }
        isWaiting = true
        // The upper bound holds when the clock was set back.
        let remaining = min(lastRefit.addingTimeInterval(minGap).timeIntervalSince(now), minGap)
        return max(settle, remaining)
    }

    /// The waiting refit ran.
    public mutating func fired(at now: Date) {
        isWaiting = false
        lastRefit = now
    }
}
