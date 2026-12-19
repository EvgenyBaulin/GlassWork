import Foundation

/// The "reached the limit, now waiting" half of the charge decision, as one pure function.
///
/// Without top-up protection the waiting zone is a single percent, so charging resumes right below the limit.
/// With it, charging stays paused until the charge has fallen by the allowed drop.
public enum ChargeHysteresis {
    /// Whether the battery is in the waiting phase after this reading.
    ///
    /// - Parameters:
    ///   - previous: The phase before this reading; nil when it is not known, after a restart or a wake.
    ///   - percent: Current charge.
    ///   - limit: The charge limit; 100 never waits.
    ///   - resume: The charge at or below which charging starts again.
    ///   - isChargingNow: Whether the battery takes charge right now; nil when the reading is missing.
    public static func isWaiting(
        previous: Bool?,
        percent: Int,
        limit: Int,
        resume: Int,
        isChargingNow: Bool?
    ) -> Bool {
        guard limit < 100 else { return false }
        if percent >= limit { return true }
        if percent <= resume { return false }
        // Between the two: the history decides. Without one, the battery shows it: paused stays paused,
        // charging keeps charging up to the limit.
        if let previous { return previous }
        return isChargingNow == false
    }
}
