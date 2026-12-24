import Foundation

/// What a click on one Dock card does. Data and presentation continue to use the feature's shared settings.
public struct DockCardOptions: Codable, Sendable, Equatable {
    public static let timerMinutesRange = 1 ... 1440

    public var usesSharedSettings = true
    public var opensCardOnClick = false
    public var timerMinutes = 25

    public init() {}

    /// Leaving the shared actions starts the card from them, so nothing changes until the owner edits it.
    public mutating func setUsesSharedSettings(_ isShared: Bool, shared: DockCardOptions) {
        if usesSharedSettings, !isShared {
            opensCardOnClick = shared.opensCardOnClick
            timerMinutes = shared.timerMinutes
        }
        usesSharedSettings = isShared
    }

    private enum CodingKeys: String, CodingKey {
        case usesSharedSettings, opensCardOnClick, timerMinutes
    }

    public init(from decoder: Decoder) throws {
        self.init()
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let range = Self.timerMinutesRange
        usesSharedSettings = try values.decodeIfPresent(Bool.self, forKey: .usesSharedSettings) ?? true
        opensCardOnClick = try values.decodeIfPresent(Bool.self, forKey: .opensCardOnClick) ?? false
        timerMinutes = try min(
            range.upperBound,
            max(range.lowerBound, values.decodeIfPresent(Int.self, forKey: .timerMinutes) ?? timerMinutes)
        )
    }
}

public extension DockSettings {
    /// The card's own actions, or the shared ones while it follows them.
    func cardOptions(for module: ModuleID) -> DockCardOptions {
        let own = cardOptions[module.rawValue] ?? DockCardOptions()
        return own.usesSharedSettings ? sharedCardActions : own
    }
}
