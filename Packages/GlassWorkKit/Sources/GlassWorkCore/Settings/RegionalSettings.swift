import Foundation
import os

/// The language the app shows. `system` follows macOS.
public enum AppLanguage: String, Codable, CaseIterable, Sendable {
    case system, english, russian

    /// The value for `AppleLanguages`; nil for the system choice.
    public var languageCode: String? {
        switch self {
        case .system: nil
        case .english: "en"
        case .russian: "ru"
        }
    }

    public init(languageCode: String?) {
        self = Self.allCases.first { $0.languageCode == languageCode } ?? .system
    }
}

public enum TimeFormat: String, Codable, CaseIterable, Sendable {
    case system, twelveHour, twentyFourHour
}

public enum FirstWeekday: String, Codable, CaseIterable, Sendable {
    case system, monday, sunday

    /// `Calendar.firstWeekday`: 1 is Sunday, 2 is Monday.
    public var calendarValue: Int? {
        switch self {
        case .system: nil
        case .monday: 2
        case .sunday: 1
        }
    }
}

/// Language, clock and week overrides. All three default to following the Mac.
public struct RegionalSettings: Codable, Sendable, Equatable {
    public var language = AppLanguage.system
    public var timeFormat = TimeFormat.system
    public var firstWeekday = FirstWeekday.system

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case language, timeFormat, firstWeekday
    }

    /// A value this version does not know falls back to the system choice, one key at a time.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        language = (try? container.decodeIfPresent(AppLanguage.self, forKey: .language)) ?? .system
        timeFormat = (try? container.decodeIfPresent(TimeFormat.self, forKey: .timeFormat)) ?? .system
        firstWeekday = (try? container.decodeIfPresent(FirstWeekday.self, forKey: .firstWeekday)) ?? .system
    }

    /// `base` itself when nothing is overridden. A chosen language replaces the language of `base` and keeps its
    /// region. `systemLanguage` stands in for the system choice: the app may have started in another language.
    public func locale(base: Locale = .current, systemLanguage: String? = nil) -> Locale {
        let cycle: Locale.HourCycle? = switch timeFormat {
        case .system: nil
        case .twelveHour: .oneToTwelve
        case .twentyFourHour: .zeroToTwentyThree
        }
        let language = (language.languageCode ?? systemLanguage).map(Locale.Language.init(identifier:))
        let changesLanguage = language.map { $0.languageCode != base.language.languageCode } ?? false
        guard changesLanguage || cycle != nil else { return base }
        var components = Locale.Components(locale: base)
        if changesLanguage, let language {
            let region = components.languageComponents.region
            components.languageComponents = Locale.Language.Components(languageCode: language.languageCode)
            components.languageComponents.region = region
        }
        if let cycle {
            components.hourCycle = cycle
        }
        return Locale(components: components)
    }

    /// `base` itself when nothing is overridden.
    public func calendar(base: Calendar = .current) -> Calendar {
        guard let value = firstWeekday.calendarValue else { return base }
        var calendar = base
        calendar.firstWeekday = value
        return calendar
    }
}

/// The settings the shared formatters and the app's text read. The app sets them whenever the settings change,
/// the widgets from the snapshot. Views that read them update when they change.
public enum RegionalFormat {
    public static let state = RegionalState()

    public static var settings: RegionalSettings {
        state.settings
    }

    /// The system's own languages when the app has told them, not the app's: it may have started in the language
    /// it was set to then. Nil leaves System to what macOS picked for the process.
    public static var systemLanguages: [String]? {
        state.systemLanguages
    }

    /// Keeps the system languages already known.
    public static func apply(_ settings: RegionalSettings) {
        state.apply(settings)
    }

    public static func apply(_ settings: RegionalSettings, systemLanguages: [String]?) {
        state.apply(settings, systemLanguages: systemLanguages)
    }

    public static var locale: Locale {
        state.locale
    }

    public static var calendar: Calendar {
        state.calendar
    }

    /// The locale numbers are written in, for the separators.
    public static var numberLocale: Locale {
        numberLocale(for: locale)
    }

    /// `locale` itself, unless the app shows another language than the Mac: that language then brings its own
    /// separators. The region's would write `23.4%` inside Russian text. Not for units or the clock, which
    /// stay the region's.
    public static func numberLocale(for locale: Locale, base: Locale = .current) -> Locale {
        guard let code = locale.language.languageCode, code != base.language.languageCode else { return locale }
        return Locale(identifier: code.identifier)
    }
}

/// Holds the regional settings for the whole process. Observable by hand, so it can be read from any thread:
/// a SwiftUI view that reads it, directly or through `loc`, is redrawn when the language or the clock changes.
/// What is worked out from the settings is kept until they change: `loc` asks for it for every string.
public final class RegionalState: Observable, Sendable {
    private struct Values: Sendable {
        var settings: RegionalSettings
        var systemLanguages: [String]?
        var localization: (available: [String], result: String?)?
        var locale: (base: Locale, result: Locale)?
    }

    private let registrar = ObservationRegistrar()
    private let values: OSAllocatedUnfairLock<Values>

    public init(settings: RegionalSettings = RegionalSettings(), systemLanguages: [String]? = nil) {
        values = OSAllocatedUnfairLock(initialState: Values(settings: settings, systemLanguages: systemLanguages))
    }

    public var settings: RegionalSettings {
        registrar.access(self, keyPath: \.settings)
        return values.withLock { $0.settings }
    }

    public var systemLanguages: [String]? {
        registrar.access(self, keyPath: \.settings)
        return values.withLock { $0.systemLanguages }
    }

    /// The language the app shows, as one of the `available` localizations. On System without known system
    /// languages it is `launchChoice`, what macOS picked for the process.
    public func localization(available: [String], launchChoice: String?) -> String? {
        registrar.access(self, keyPath: \.settings)
        return values.withLock { values in
            if let cached = values.localization, cached.available == available {
                return cached.result
            }
            let language = values.settings.language
            let choice = language == .system && values.systemLanguages == nil ? launchChoice : nil
            let result = choice.flatMap { available.contains($0) ? $0 : nil }
                ?? language.localization(available: available, systemLanguages: values.systemLanguages ?? [])
            values.localization = (available, result)
            return result
        }
    }

    public var locale: Locale {
        registrar.access(self, keyPath: \.settings)
        let base = Locale.current
        return values.withLock { values in
            if let cached = values.locale, cached.base == base {
                return cached.result
            }
            let settings = values.settings
            let system = settings.language == .system ? values.systemLanguages?.first : nil
            let result = settings.locale(base: base, systemLanguage: system)
            values.locale = (base, result)
            return result
        }
    }

    /// Written in the app's language too: weekday and month names come from the calendar's locale.
    public var calendar: Calendar {
        let locale = locale
        var base = Calendar.current
        if base.locale?.language.languageCode != locale.language.languageCode {
            base.locale = locale
        }
        return settings.calendar(base: base)
    }

    /// Keeps the system languages already known. Observers hear only of a real change.
    public func apply(_ settings: RegionalSettings) {
        apply(settings, systemLanguages: values.withLock { $0.systemLanguages })
    }

    public func apply(_ settings: RegionalSettings, systemLanguages: [String]?) {
        let unchanged = values.withLock { $0.settings == settings && $0.systemLanguages == systemLanguages }
        guard !unchanged else { return }
        registrar.withMutation(of: self, keyPath: \.settings) {
            values.withLock { $0 = Values(settings: settings, systemLanguages: systemLanguages) }
        }
    }
}
