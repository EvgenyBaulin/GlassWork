import Foundation
import GlassWorkCore

/// Numbers, sizes, durations, lists and dates in the language the app shows. Foundation's own formatters follow the
/// language of the process, which is not the app's: a widget extension is started by macOS in the system language.
public enum LocalizedFormat {
    /// `1.2 GB` or `1,2 ГБ`. Zero is a number too, not the word "Zero".
    public static func bytes(_ count: Double, locale: Locale = AppLocalization.numberLocale) -> String {
        let value = Int64(max(count, 0).rounded())
        let style = ByteCountFormatStyle(style: .file, allowedUnits: value == 0 ? .kb : .all, spellsOutZero: false)
        return value.formatted(style.locale(locale))
    }

    /// `6.2 GB` or `6,2 ГБ`: the figure of `Format.size` with its unit in the app's language.
    public static func size(_ value: Double) -> String {
        localizedUnit(Format.size(value))
    }

    /// `12G` or `12Г`, precise `1.25 GB` or `1,25 ГБ`: the figure of `Format.bytes` in the app's language.
    public static func bytes(_ value: Double, style: NumberStyle) -> String {
        localizedUnit(Format.bytes(value, style: style))
    }

    /// `4.2 MB/s` or `4.2 МБ/с`: the speed of `Format.rate` with its unit in the app's language.
    public static func rate(_ bytesPerSecond: Double, style: NumberStyle = .compact) -> String {
        localizedUnit(Format.rate(bytesPerSecond, style: style))
    }

    public static func bitRate(_ bytesPerSecond: Double, style: NumberStyle = .compact) -> String {
        localizedUnit(Format.bitRate(bytesPerSecond, style: style))
    }

    public static func rateParts(_ bytesPerSecond: Double, bits: Bool = false) -> (value: String, unit: String) {
        let parts = Format.rateParts(bytesPerSecond, bits: bits)
        return (localizedUnit(parts.value), localizedUnit(parts.unit))
    }

    /// Translates the unit that ends a figure such as `4.2 MB/s`, `999M/s` or `GB`, from the catalog, and writes
    /// the figure before it with the decimal separator of the app's language.
    public static func localizedUnit(_ text: String) -> String {
        let start = text.firstIndex(where: \.isLetter) ?? text.endIndex
        let separator = AppLocalization.numberLocale.decimalSeparator ?? "."
        let figure = text[..<start].replacingOccurrences(of: ".", with: separator)
        guard start < text.endIndex else { return figure }
        return figure + loc(String.LocalizationValue(String(text[start...])))
    }

    /// `3d 4h` or `3 д 4 ч`: the two largest units, from the catalog.
    public static func duration(_ interval: TimeInterval) -> String {
        let total = max(0, Int(interval.rounded(.down)))
        let days = total / 86400
        let hours = total % 86400 / 3600
        let minutes = total % 3600 / 60
        switch total {
        case 86400...: return loc("\(days)d \(hours)h")
        case 3600...: return minutes == 0 ? loc("\(hours)h") : loc("\(hours)h \(minutes)m")
        case 60...: return loc("\(minutes)m")
        default: return loc("\(total)s")
        }
    }

    /// `a, b and c` or `a, b и c`. A future date never reads as "in a moment": `now` is the latest it can be.
    public static func list(_ items: [String], locale: Locale = AppLocalization.locale) -> String {
        items.formatted(.list(type: .and, width: .standard).locale(locale))
    }

    /// `1 min. ago` or `1 мин. назад`, `now` or `сейчас` for the moment itself, never ahead of `now`.
    public static func relative(
        _ date: Date,
        to now: Date,
        style: RelativeDateTimeFormatter.UnitsStyle = .short,
        locale: Locale = AppLocalization.locale
    ) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = locale
        formatter.unitsStyle = style
        formatter.dateTimeStyle = .named
        return formatter.localizedString(for: min(date, now), relativeTo: now)
    }

    /// A date from a template such as `EEE jmm`, with the app's language, clock and calendar.
    public static func date(
        _ date: Date,
        template: String,
        locale: Locale = AppLocalization.locale,
        calendar: Calendar = RegionalFormat.calendar
    ) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.setLocalizedDateFormatFromTemplate(template)
        return formatter.string(from: date)
    }
}

public extension CompactDuration {
    /// The same figure in the app's language.
    static func localized(_ interval: TimeInterval) -> String {
        LocalizedFormat.duration(interval)
    }
}
