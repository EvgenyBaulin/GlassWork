import Foundation

/// Writing a Keep Awake option the way the module's option rows do: a value equal to its default is not stored.
public extension [String: String] {
    mutating func setOption(_ key: String, to value: String, default fallback: String) {
        self[key] = value == fallback ? nil : value
    }

    mutating func setFlag(_ key: String, to value: Bool, default fallback: Bool) {
        setOption(key, to: String(value), default: String(fallback))
    }
}

public extension KeepAwakeRule {
    /// The lengths the default duration can take, in minutes. Zero keeps it on until it is turned off.
    static let durationChoices = [0, 15, 60, 120, 300]
    /// The battery levels it can stop at. Zero never stops for the battery.
    static let batteryFloorChoices = [0, 10, 20, 30]
}
