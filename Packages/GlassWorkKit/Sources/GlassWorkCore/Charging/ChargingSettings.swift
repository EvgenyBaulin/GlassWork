import Foundation

/// Saved battery charging choices. Everything is off until the user turns it on.
///
/// Nothing here is optional on purpose: saving overlays the new JSON on the old file,
/// so a key that disappears from the encoded value would keep its old content.
public struct ChargingSettings: Sendable, Equatable {
    /// Stops charging at `limit`. Every other option works only while this is on.
    public var isEnabled = false
    public var limit = 80
    /// Top-up protection: after reaching the limit, charging stays paused until the charge has fallen by
    /// `sailingRange` percent. The keys keep their first name so saved settings carry over.
    public var isSailingEnabled = false
    public var sailingRange = 10
    /// Pauses charging while the battery is at or above `heatCelsius`.
    public var isHeatProtectionEnabled = false
    public var heatCelsius = 35.0
    /// Offers a button that charges to 100 % once.
    public var isTopUpEnabled = false
    /// Offers a button that runs from the battery while plugged in, down to the limit.
    public var isDischargeEnabled = false
    /// Keeps charging paused through sleep. Off: charging goes back to normal before every sleep.
    public var keepsLimitDuringSleep = false

    public static let limitRange = 20 ... 100
    public static let sailingRangeRange = 1 ... 20
    /// What the picker offers; a saved value outside it is still shown.
    public static let sailingRangeChoices = [5, 10, 15, 20]
    public static let heatRange = 30.0 ... 45.0
    /// Charging resumes this far below the heat threshold, so it does not flicker at the edge.
    public static let heatHysteresis = 2.0

    public init() {}

    /// A hand edit cannot put the limit anywhere odd.
    public var clampedLimit: Int {
        Swift.min(Swift.max(limit, Self.limitRange.lowerBound), Self.limitRange.upperBound)
    }

    public var clampedSailingRange: Int {
        Swift.min(Swift.max(sailingRange, Self.sailingRangeRange.lowerBound), Self.sailingRangeRange.upperBound)
    }

    public var clampedHeatCelsius: Double {
        guard heatCelsius.isFinite else { return 35 }
        return Swift.min(Swift.max(heatCelsius, Self.heatRange.lowerBound), Self.heatRange.upperBound)
    }

    /// Where charging starts again after the battery reached the limit. Without sailing it is one percent below.
    /// Never below the lowest limit, so a Mac that holds by running from its battery cannot drain itself.
    public var resumePercent: Int {
        let range = isSailingEnabled ? clampedSailingRange : 1
        let floor = Swift.min(Self.limitRange.lowerBound, clampedLimit - 1)
        return Swift.max(clampedLimit - range, floor)
    }
}

extension ChargingSettings: Codable {
    private enum CodingKeys: String, CodingKey {
        case isEnabled, limit, isSailingEnabled, sailingRange, isHeatProtectionEnabled, heatCelsius
        case isTopUpEnabled, isDischargeEnabled, keepsLimitDuringSleep
    }

    /// One bad hand edit falls back to the default instead of losing the whole section.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func lossy<Value: Decodable>(_ key: CodingKeys, _ fallback: Value) -> Value {
            (try? container.decodeIfPresent(Value.self, forKey: key)) ?? fallback
        }
        isEnabled = lossy(.isEnabled, false)
        limit = lossy(.limit, 80)
        isSailingEnabled = lossy(.isSailingEnabled, false)
        sailingRange = lossy(.sailingRange, 10)
        isHeatProtectionEnabled = lossy(.isHeatProtectionEnabled, false)
        heatCelsius = lossy(.heatCelsius, 35)
        isTopUpEnabled = lossy(.isTopUpEnabled, false)
        isDischargeEnabled = lossy(.isDischargeEnabled, false)
        keepsLimitDuringSleep = lossy(.keepsLimitDuringSleep, false)
    }
}
