import Foundation

public extension Date.FormatStyle {
    /// The same style, written in the app's language and with the clock the user chose. Identical to the style
    /// itself when both follow the system.
    var regional: Date.FormatStyle {
        var style = self
        style.locale = RegionalFormat.locale
        return style
    }

    func regional(_ settings: RegionalSettings, base: Locale = .current) -> Date.FormatStyle {
        var style = self
        style.locale = settings.locale(base: base)
        return style
    }
}

public extension Date {
    /// The time of day, like `14:05` or `2:05 PM`, in the user's clock.
    var timeText: String {
        timeText(using: RegionalFormat.settings)
    }

    /// A short date and the time of day, in the user's clock.
    var dateTimeText: String {
        formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).regional)
    }

    func timeText(using settings: RegionalSettings, base: Locale = .current, timeZone: TimeZone = .current) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .shortened).regional(settings, base: base)
        style.timeZone = timeZone
        return formatted(style)
    }
}

public extension Date {
    /// The time of day split for a big clock face: `3:47` and `PM`. The period is nil on a 24-hour clock and for
    /// languages that write it before the time, which then come whole in `time`.
    func timeParts(
        using settings: RegionalSettings,
        base: Locale = .current,
        timeZone: TimeZone = .current
    ) -> (time: String, period: String?) {
        let text = timeText(using: settings, base: base, timeZone: timeZone)
        let separators = CharacterSet.whitespaces.union(CharacterSet(charactersIn: "\u{202F}\u{00A0}"))
        guard let cut = text.rangeOfCharacter(from: separators, options: .backwards) else { return (text, nil) }
        let period = String(text[cut.upperBound...])
        guard !period.isEmpty, period.rangeOfCharacter(from: .decimalDigits) == nil else { return (text, nil) }
        return (String(text[..<cut.lowerBound]), period)
    }
}
