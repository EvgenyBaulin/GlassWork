import Foundation

public enum WeatherWindUnit: String, Codable, CaseIterable, Sendable {
    case system, metresPerSecond, kilometresPerHour, milesPerHour, knots

    public var unit: UnitSpeed? {
        switch self {
        case .system: nil
        case .metresPerSecond: .metersPerSecond
        case .kilometresPerHour: .kilometersPerHour
        case .milesPerHour: .milesPerHour
        case .knots: .knots
        }
    }
}

public enum WeatherPrecipitationUnit: String, Codable, CaseIterable, Sendable {
    case millimetres, inches

    public func value(_ millimetres: Double) -> Double {
        self == .inches ? millimetres / 25.4 : millimetres
    }
}

/// Weather units are independent of hardware sensors after the user chooses an override.
public struct WeatherOptions: Codable, Equatable, Sendable {
    /// Nil preserves the previously shared sensor unit. Encoded as null so reset cannot revive an old override.
    public var temperature: TemperatureUnit?
    public var wind = WeatherWindUnit.system
    public var precipitation = WeatherPrecipitationUnit.millimetres
    public var showsFeelsLike = true
    public var showsHumidity = true
    public var showsWind = true
    public var showsUV = true
    /// Nil retains the existing forecast layout and contextual rain chart until explicitly changed.
    private var precipitationPreference: Bool?
    public var showsPrecipitation: Bool {
        get { precipitationPreference ?? false }
        set { precipitationPreference = newValue }
    }

    public var showsRainChart: Bool { precipitationPreference ?? true }
    /// Minus one keeps each surface's existing capacity; zero hides the forecast.
    public var hours = -1
    public var days = -1

    public init() {}

    public func degrees(_ celsius: Double, shared: TemperatureUnit = Format.temperatureUnit) -> String {
        Format.temperature(celsius, unit: temperature ?? shared).filter { !$0.isLetter && !$0.isWhitespace }
    }

    public func temperatureValue(_ celsius: Double, shared: TemperatureUnit = Format.temperatureUnit) -> Double {
        let unit = temperature ?? shared
        let fahrenheit = unit == .fahrenheit || (unit == .system && Locale.current.measurementSystem == .us)
        return fahrenheit ? celsius * 9 / 5 + 32 : celsius
    }

    /// The service stores wind in metres per second and precipitation in millimetres.
    public func windSpeed(_ metresPerSecond: Double, locale: Locale = RegionalFormat.locale) -> String {
        let formatter = MeasurementFormatter()
        formatter.locale = locale
        formatter.unitStyle = .short
        formatter.numberFormatter.maximumFractionDigits = 1
        let source = Measurement(value: metresPerSecond, unit: UnitSpeed.metersPerSecond)
        if let unit = wind.unit {
            formatter.unitOptions = .providedUnit
            return formatter.string(from: source.converted(to: unit))
        }
        return source.formatted(.measurement(
            width: .abbreviated, usage: .wind, numberFormatStyle: .number.precision(.fractionLength(0))
        ).locale(locale))
    }

    public func precipitationText(_ millimetres: Double, locale: Locale = RegionalFormat.locale) -> String {
        let formatter = MeasurementFormatter()
        formatter.locale = locale
        formatter.unitStyle = .short
        formatter.unitOptions = .providedUnit
        formatter.numberFormatter.maximumFractionDigits = 2
        let unit: UnitLength = precipitation == .inches ? .inches : .millimeters
        return formatter.string(from: Measurement(value: precipitation.value(millimetres), unit: unit))
    }

    public func hourCount(capacity: Int) -> Int { hours < 0 ? capacity : min(max(hours, 0), capacity) }
    public func dayCount(capacity: Int) -> Int { days < 0 ? capacity : min(max(days, 0), capacity) }

    private enum CodingKeys: String, CodingKey {
        case temperature, wind, precipitation, showsFeelsLike, showsHumidity, showsWind, showsUV
        case showsPrecipitation, hours, days
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        temperature = try? values.decodeIfPresent(TemperatureUnit.self, forKey: .temperature)
        wind = (try? values.decode(WeatherWindUnit.self, forKey: .wind)) ?? .system
        precipitation = (try? values.decode(WeatherPrecipitationUnit.self, forKey: .precipitation)) ?? .millimetres
        showsFeelsLike = (try? values.decode(Bool.self, forKey: .showsFeelsLike)) ?? true
        showsHumidity = (try? values.decode(Bool.self, forKey: .showsHumidity)) ?? true
        showsWind = (try? values.decode(Bool.self, forKey: .showsWind)) ?? true
        showsUV = (try? values.decode(Bool.self, forKey: .showsUV)) ?? true
        precipitationPreference = try? values.decodeIfPresent(Bool.self, forKey: .showsPrecipitation)
        hours = min(max((try? values.decode(Int.self, forKey: .hours)) ?? -1, -1), 12)
        days = min(max((try? values.decode(Int.self, forKey: .days)) ?? -1, -1), 7)
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(temperature, forKey: .temperature)
        try values.encode(wind, forKey: .wind)
        try values.encode(precipitation, forKey: .precipitation)
        try values.encode(showsFeelsLike, forKey: .showsFeelsLike)
        try values.encode(showsHumidity, forKey: .showsHumidity)
        try values.encode(showsWind, forKey: .showsWind)
        try values.encode(showsUV, forKey: .showsUV)
        try values.encode(precipitationPreference, forKey: .showsPrecipitation)
        try values.encode(hours, forKey: .hours)
        try values.encode(days, forKey: .days)
    }
}
