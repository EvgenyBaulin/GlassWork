import Foundation

/// One card per module. Data and presentation continue to use the feature's shared settings.
public struct DockCardOptions: Codable, Sendable, Equatable {
    public var usesSharedSettings = true
    public var opensCardOnClick = false
    public var timerMinutes = 25

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case usesSharedSettings, opensCardOnClick, timerMinutes
    }

    public init(from decoder: Decoder) throws {
        self.init()
        let values = try decoder.container(keyedBy: CodingKeys.self)
        usesSharedSettings = try values.decodeIfPresent(Bool.self, forKey: .usesSharedSettings) ?? true
        opensCardOnClick = try values.decodeIfPresent(Bool.self, forKey: .opensCardOnClick) ?? false
        timerMinutes = try min(1440, max(1, values.decodeIfPresent(Int.self, forKey: .timerMinutes) ?? 25))
    }

    public var resolved: Self {
        guard !usesSharedSettings else { return Self() }
        var result = self
        result.timerMinutes = min(1440, max(1, timerMinutes))
        return result
    }
}

public extension DockSettings {
    func cardOptions(for module: ModuleID) -> DockCardOptions {
        let stored = cardOptions[module.rawValue] ?? DockCardOptions()
        guard stored.usesSharedSettings else { return stored.resolved }
        var shared = sharedCardActions
        shared.usesSharedSettings = false
        var result = shared.resolved
        result.usesSharedSettings = true
        return result
    }

    mutating func resetCard(_ module: ModuleID) {
        // Encode defaults explicitly so overlay cannot restore an older override.
        cardOptions[module.rawValue] = DockCardOptions()
    }
}
