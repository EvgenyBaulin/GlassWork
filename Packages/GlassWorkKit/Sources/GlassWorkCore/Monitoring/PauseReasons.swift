import Foundation

/// Why background reading is stopped. Each cause comes and goes on its own, and reading starts again only when
/// none is left: waking the Mac must not resume a screen that is still locked.
public struct PauseReasons: OptionSet, Sendable {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    /// The Mac is asleep.
    public static let sleeping = PauseReasons(rawValue: 1 << 0)
    /// The displays are asleep.
    public static let displayAsleep = PauseReasons(rawValue: 1 << 1)
    /// The screen is locked.
    public static let locked = PauseReasons(rawValue: 1 << 2)
    /// Another user's session is in front.
    public static let sessionInactive = PauseReasons(rawValue: 1 << 3)

    public var isPaused: Bool {
        !isEmpty
    }
}
