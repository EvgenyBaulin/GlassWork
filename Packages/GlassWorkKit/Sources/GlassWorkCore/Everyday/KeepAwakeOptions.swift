import Foundation

/// Writing a Keep Awake option the way the module's option rows do: a value equal to its default is not stored.
public extension [String: String] {
    mutating func setOption(_ key: String, to value: String, default fallback: String) {
        self[key] = value == fallback ? nil : value
    }

    mutating func setFlag(_ key: String, to value: Bool, default fallback: Bool) {
        setOption(key, to: String(value), default: String(fallback))
    }

    /// Every trigger is off until switched on.
    mutating func setTrigger(_ trigger: KeepAwakeTrigger, isOn: Bool) {
        setFlag(trigger.optionKey, to: isOn, default: false)
    }
}

public extension KeepAwakeRule {
    /// The lengths offered everywhere until the user picks others, in minutes.
    static let defaultPresets = [15, 60, 120, 300]
    /// The lengths that can be picked as quick ones.
    static let presetChoices = [5, 15, 30, 45, 60, 90, 120, 180, 300, 480, 720]
    /// More than this would not fit the cards.
    static let presetLimit = 6
    static let longestMinutes = 1440
    /// The battery levels it can stop at. Zero never stops for the battery.
    static let batteryFloorChoices = [0, 10, 20, 30]

    /// The stored quick lengths, shortest first. Nothing stored means the defaults.
    static func presets(from text: String?) -> [Int] {
        guard let text else { return defaultPresets }
        let minutes = text.split(separator: ",").compactMap { Int($0) }.filter { (1 ... longestMinutes).contains($0) }
        return Array(Set(minutes).sorted().prefix(presetLimit))
    }

    /// The lengths the default duration can take. Zero keeps it on until it is turned off.
    var durationChoices: [Int] {
        [0] + Set(presets + (minutes > 0 ? [minutes] : [])).sorted()
    }

    /// Every Keep Awake option back to its default; what other versions stored stays.
    static func resetting(_ options: [String: String]) -> [String: String] {
        let keys = [
            ItemOption.keepAwakeMinutes, ItemOption.keepAwakeBatteryFloor, ItemOption.letsDisplaySleep,
            ItemOption.keepAwakeApps, "presets", "scheduleFrom", "scheduleTo", "scheduleDays", "ignoredAgents",
            "ignoredBuildTools", "downloadFolders",
        ] + KeepAwakeTrigger.allCases.map(\.optionKey)
        return options.filter { !keys.contains($0.key) }
    }
}
