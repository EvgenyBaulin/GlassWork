import Foundation

public enum WorldClockSeconds: String, Codable, CaseIterable, Sendable {
    case automatic, show, hide

    public func resolves(_ automatic: Bool) -> Bool {
        switch self {
        case .automatic: automatic
        case .show: true
        case .hide: false
        }
    }
}

/// Clock appearance inherits the regional format unless this feature explicitly overrides it.
public struct WorldClockOptions: Codable, Sendable, Equatable {
    public var format = TimeFormat.system
    public var seconds = WorldClockSeconds.automatic
    public var showsLabels = true
    public var showsDate = true
    public var showsOffset = true
    public var showsWorkingHours = false
    public var workStart = 9
    public var workEnd = 18
    /// Empty keeps small clocks local, as before.
    public var primaryCityID = ""
    public var labels: [String: String] = [:]

    public init() {}

    public init(options: [String: String]) {
        format = options.choice("clockFormat", default: .system)
        seconds = options.choice("clockSeconds", default: .automatic)
        showsLabels = options.flag("clockShowLabels", default: true)
        showsDate = options.flag("clockShowDate", default: true)
        showsOffset = options.flag("clockShowOffset", default: true)
        showsWorkingHours = options.flag("clockShowWorkingHours", default: false)
        workStart = min(max(options.number("clockWorkStart", default: 9), 0), 23)
        workEnd = min(max(options.number("clockWorkEnd", default: 18), 0), 23)
        primaryCityID = options["clockPrimaryCity"] ?? ""
        for (key, value) in options where key.hasPrefix("clockLabel:") {
            labels[String(key.dropFirst("clockLabel:".count))] = value
        }
    }

    public func label(for city: WorldCity) -> String {
        let label = labels[city.id]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return label.isEmpty ? city.name : label
    }

    public var regional: RegionalSettings {
        var result = RegionalFormat.settings
        if format != .system { result.timeFormat = format }
        return result
    }

    public static func resetting(_ values: [String: String]) -> [String: String] {
        let defaults = WorldClockOptions().values
        var result = values.filter { !defaults.keys.contains($0.key) && !$0.key.hasPrefix("clockLabel:") }
        result.merge(defaults) { _, value in value }
        result[ItemOption.showsTwoCities] = "false"
        return result
    }

    public func locale(regional: RegionalSettings = RegionalFormat.settings, base: Locale = .current) -> Locale {
        var resolved = regional
        if format != .system { resolved.timeFormat = format }
        return resolved.locale(base: base)
    }

    public func timeText(at date: Date, zone: TimeZone, includeSeconds: Bool = false) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .shortened, timeZone: zone).regional
        style.locale = locale(base: RegionalFormat.locale)
        if seconds.resolves(includeSeconds) { style = style.second(.twoDigits) }
        return date.formatted(style)
    }

    public func isWorking(at date: Date, zone: TimeZone) -> Bool {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let hour = calendar.component(.hour, from: date)
        return workStart <= workEnd ? (workStart ..< workEnd).contains(hour) : hour >= workStart || hour < workEnd
    }

    public var values: [String: String] {
        var result = [
            "clockFormat": format.rawValue, "clockSeconds": seconds.rawValue,
            "clockShowLabels": String(showsLabels), "clockShowDate": String(showsDate),
            "clockShowOffset": String(showsOffset), "clockShowWorkingHours": String(showsWorkingHours),
            "clockWorkStart": String(workStart), "clockWorkEnd": String(workEnd), "clockPrimaryCity": primaryCityID,
        ]
        for (id, label) in labels { result["clockLabel:" + id] = label }
        return result
    }

    public init(from decoder: Decoder) throws {
        try self.init(options: decoder.singleValueContainer().decode([String: String].self))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(values)
    }
}
