import Foundation

/// What the Timestamp widget reads and writes: a moment as Unix seconds, milliseconds, ISO 8601 and local time.
public enum TimestampTool {
    /// Years the widget converts. Outside them a typed number is more likely a mistake than a date, and
    /// `Date` formatting of far years gives nonsense.
    public static let validYears = 1 ... 9999
    /// Smallest and largest Unix second inside `validYears`.
    public static let secondsRange: ClosedRange<Int64> = -62_135_596_800 ... 253_402_300_799
    /// A whole number with this many digits or more is milliseconds: 1e11 s is the year 5138, 1e11 ms is 1973.
    static let millisecondThreshold: Int64 = 100_000_000_000

    /// The moment a text names, or nil when it is none. Tried in this order: a whole number (seconds, or
    /// milliseconds from 12 digits), an ISO 8601 date or date and time, a date and time without a zone
    /// (taken in `timeZone`).
    public static func parse(_ text: String, timeZone: TimeZone = .current) -> Date? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let number = Int64(trimmed) {
            return date(fromNumber: number)
        }
        return iso(trimmed, timeZone: timeZone)
    }

    /// A whole number of seconds or of milliseconds. Fractions of a second are not read from numbers.
    static func date(fromNumber number: Int64) -> Date? {
        let magnitude = number.magnitude
        let seconds = magnitude >= UInt64(millisecondThreshold) ? floorDiv(number, 1000) : number
        guard secondsRange.contains(seconds) else { return nil }
        let fraction = magnitude >= UInt64(millisecondThreshold) ? Double(number - seconds * 1000) / 1000 : 0
        return Date(timeIntervalSince1970: Double(seconds) + fraction)
    }

    private static func floorDiv(_ value: Int64, _ divisor: Int64) -> Int64 {
        let quotient = value / divisor
        return value % divisor < 0 ? quotient - 1 : quotient
    }

    private static func iso(_ text: String, timeZone: TimeZone) -> Date? {
        // The system's ISO formatter rolls an impossible day or offset over ("2026-02-30" into March), so the fields
        // are checked first.
        guard hasValidFields(text) else { return nil }
        for options: ISO8601DateFormatter.Options in [
            [.withInternetDateTime, .withFractionalSeconds], [.withInternetDateTime],
        ] {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = options
            if let date = formatter.date(from: text), isInRange(date) { return date }
        }
        // No zone: a date, or a date and a time with a space or a T, read on the local clock.
        let formats = [
            "yyyy-MM-dd'T'HH:mm:ss",
            "yyyy-MM-dd HH:mm:ss",
            "yyyy-MM-dd'T'HH:mm",
            "yyyy-MM-dd HH:mm",
            "yyyy-MM-dd",
        ]
        for format in formats {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = timeZone
            formatter.dateFormat = format
            // A lenient formatter would turn "2026-02-31" into March.
            formatter.isLenient = false
            if let date = formatter.date(from: text), isInRange(date) { return date }
        }
        return nil
    }

    /// Whether a date and time with a zone, "2026-02-28T12:00:00.5+05:30", names a real day, a real time and an
    /// offset of at most 18 hours. Text of another shape is left for the formatters to refuse.
    static func hasValidFields(_ text: String) -> Bool {
        let pattern = /^(\d{4})-(\d{2})-(\d{2})[Tt](\d{2}):(\d{2}):(\d{2})(?:\.\d+)?(?:[Zz]|([+-])(\d{2}):?(\d{2}))$/
        guard let match = text.wholeMatch(of: pattern),
              let year = Int(match.1), let month = Int(match.2), let day = Int(match.3),
              let hour = Int(match.4), let minute = Int(match.5), let second = Int(match.6)
        else { return true }
        guard (1 ... 12).contains(month), hour < 24, minute < 60, second < 60 else { return false }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let first = DateComponents(calendar: calendar, year: year, month: month, day: 1).date
        guard let first, let days = calendar.range(of: .day, in: .month, for: first), days.contains(day) else {
            return false
        }
        if let offsetHours = match.8.flatMap({ Int($0) }), let offsetMinutes = match.9.flatMap({ Int($0) }) {
            return offsetMinutes < 60 && offsetHours * 60 + offsetMinutes <= 18 * 60
        }
        return true
    }

    static func isInRange(_ date: Date) -> Bool {
        let seconds = date.timeIntervalSince1970.rounded(.down)
        return seconds >= Double(secondsRange.lowerBound) && seconds <= Double(secondsRange.upperBound)
    }

    // MARK: Output

    public static func unixSeconds(_ date: Date) -> Int64 {
        Int64(date.timeIntervalSince1970.rounded(.down))
    }

    public static func milliseconds(_ date: Date) -> Int64 {
        Int64((date.timeIntervalSince1970 * 1000).rounded(.down))
    }

    /// "2026-11-02T17:28:00Z": UTC, whole seconds.
    public static func isoString(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }

    /// "Mon 2 Nov, 20:28": the weekday, the day and the time on the clock of `timeZone`.
    public static func localString(
        _ date: Date,
        timeZone: TimeZone = .current,
        locale: Locale = .current
    ) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        // Two templates joined by a comma: one template makes some locales put "at" between day and time.
        formatter.setLocalizedDateFormatFromTemplate("EEE d MMM")
        let day = formatter.string(from: date)
        formatter.setLocalizedDateFormatFromTemplate("HH:mm")
        return "\(day), \(formatter.string(from: date))"
    }

    /// The tile shows the current second count in two lines: the first four digits and the rest.
    public static func tileLines(_ date: Date) -> (head: String, tail: String) {
        let digits = String(unixSeconds(date))
        guard digits.count > 4, !digits.hasPrefix("-") else { return (digits, "") }
        return (String(digits.prefix(4)), String(digits.dropFirst(4)))
    }
}

/// The four values the card lists for one moment, ready to show and to copy.
public struct TimestampRows: Sendable, Equatable {
    public var unix: String
    public var milliseconds: String
    public var iso: String
    public var local: String

    public init(_ date: Date, timeZone: TimeZone = .current, locale: Locale = .current) {
        unix = String(TimestampTool.unixSeconds(date))
        milliseconds = String(TimestampTool.milliseconds(date))
        iso = TimestampTool.isoString(date)
        local = TimestampTool.localString(date, timeZone: timeZone, locale: locale)
    }
}
