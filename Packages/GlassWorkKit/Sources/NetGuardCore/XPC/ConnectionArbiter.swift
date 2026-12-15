import Foundation

/// Decides which authenticated app connection the filter listens to.
///
/// Connections get increasing accept sequence numbers. A newer connection is promoted only when there is
/// no live current one: the current connection was invalidated, or sent nothing for `liveWindow`. A second
/// app instance therefore cannot take the link over from a running one, and an older connection can never
/// become current again.
public struct ConnectionArbiter: Sendable {
    public static let liveWindow: TimeInterval = FlowDecider.appAbsentAfter

    public enum Verdict: Equatable, Sendable {
        case current
        /// The sender becomes current; `replacing` is true when a previous (silent) current is dropped.
        case promote(replacing: Bool)
        case refuse
    }

    public private(set) var currentSequence: UInt64 = 0
    public private(set) var hasCurrent = false
    private var lastMessageAt: Date?

    public init() {}

    public mutating func authorize(sequence: UInt64, now: Date) -> Verdict {
        if hasCurrent, sequence == currentSequence {
            lastMessageAt = now
            return .current
        }
        guard sequence > currentSequence else { return .refuse }
        if hasCurrent, isLive(now: now) {
            return .refuse
        }
        let replacing = hasCurrent
        currentSequence = sequence
        hasCurrent = true
        lastMessageAt = now
        return .promote(replacing: replacing)
    }

    /// The connection with `sequence` was invalidated.
    public mutating func gone(sequence: UInt64) {
        if hasCurrent, sequence == currentSequence {
            hasCurrent = false
            lastMessageAt = nil
        }
    }

    private func isLive(now: Date) -> Bool {
        guard let last = lastMessageAt else { return false }
        let age = now.timeIntervalSince(last)
        return age >= 0 && age <= Self.liveWindow
    }
}
