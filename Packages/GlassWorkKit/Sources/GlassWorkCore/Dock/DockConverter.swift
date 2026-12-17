import Foundation

public enum ConverterCategory: String, CaseIterable, Sendable {
    case temperature, length, weight, currency

    /// Unit identifiers in the order the menu lists them; currencies come from the saved rates instead.
    public var unitIDs: [String] {
        switch self {
        case .temperature: ["c", "f", "k"]
        case .length: ["km", "m", "cm", "mm", "mi", "yd", "ft", "in"]
        case .weight: ["kg", "g", "lb", "oz"]
        case .currency: []
        }
    }

    public var defaultPair: (from: String, to: String) {
        switch self {
        case .temperature: ("c", "f")
        case .length: ("km", "mi")
        case .weight: ("kg", "lb")
        case .currency: ("USD", "RUB")
        }
    }
}

/// Converts between units with Foundation's measurements, and between currencies with the rates already saved.
public enum UnitConverter {
    private static let dimensions: [String: (symbol: String, unit: Dimension)] = [
        "c": ("°C", UnitTemperature.celsius), "f": ("°F", UnitTemperature.fahrenheit),
        "k": ("K", UnitTemperature.kelvin),
        "km": ("km", UnitLength.kilometers), "m": ("m", UnitLength.meters),
        "cm": ("cm", UnitLength.centimeters), "mm": ("mm", UnitLength.millimeters),
        "mi": ("mi", UnitLength.miles), "yd": ("yd", UnitLength.yards),
        "ft": ("ft", UnitLength.feet), "in": ("in", UnitLength.inches),
        "kg": ("kg", UnitMass.kilograms), "g": ("g", UnitMass.grams),
        "lb": ("lb", UnitMass.pounds), "oz": ("oz", UnitMass.ounces),
    ]

    /// What is written next to a number: "°C", "km", or a currency code as it is.
    public static func symbol(_ id: String) -> String {
        dimensions[id]?.symbol ?? id
    }

    public static func convert(_ value: Double, from: String, to destination: String) -> Double? {
        guard let source = dimensions[from]?.unit, let target = dimensions[destination]?.unit,
              type(of: source) == type(of: target)
        else { return nil }
        let result = Measurement(value: value, unit: source).converted(to: target).value
        return result.isFinite ? result : nil
    }

    public static func convert(
        _ value: Double,
        from: String,
        to destination: String,
        category: ConverterCategory,
        quotes: [RateQuote]
    ) -> Double? {
        guard category == .currency else { return convert(value, from: from, to: destination) }
        return CurrencyRates.rate(from: from, to: destination, quotes: quotes).map { value * $0 }
    }

    /// A typed number: the point or the comma is the decimal mark, spaces are ignored.
    public static func parse(_ text: String) -> Double? {
        let cleaned = text.filter { !$0.isWhitespace }.replacingOccurrences(of: ",", with: ".")
        guard !cleaned.isEmpty, cleaned.count <= 24 else { return nil }
        let allowed = cleaned.allSatisfy { $0.isASCII && ($0.isNumber || $0 == "." || $0 == "-") }
        guard allowed, let value = Double(cleaned), value.isFinite else { return nil }
        return value
    }

    /// Up to four decimals, in the locale's separator, without grouping.
    public static func format(_ value: Double, locale: Locale = .current) -> String {
        let rounded = (value * 1e4).rounded() / 1e4
        let shown = rounded == 0 ? 0 : rounded
        return shown.formatted(.number.precision(.fractionLength(0 ... 4)).grouping(.never).locale(locale))
    }
}

/// Currency rates by walking the saved quotes: a direct quote, its inverse, or a path through other currencies
/// (USD to EUR by way of RUB).
public enum CurrencyRates {
    public static func codes(_ quotes: [RateQuote]) -> [String] {
        var seen: Set<String> = []
        var list: [String] = []
        for quote in quotes {
            for code in [quote.pair.base, quote.pair.quote] where seen.insert(code).inserted {
                list.append(code)
            }
        }
        return list
    }

    public static func rate(from: String, to destination: String, quotes: [RateQuote]) -> Double? {
        if from == destination { return 1 }
        var best: [String: Double] = [from: 1]
        var queue = [from]
        while !queue.isEmpty {
            let code = queue.removeFirst()
            guard let factor = best[code] else { continue }
            for quote in quotes where quote.value > 0 {
                let next: (String, Double)? = if quote.pair.base == code {
                    (quote.pair.quote, factor * quote.value)
                } else if quote.pair.quote == code {
                    (quote.pair.base, factor / quote.value)
                } else {
                    nil
                }
                if let next, best[next.0] == nil {
                    best[next.0] = next.1
                    queue.append(next.0)
                }
            }
        }
        return best[destination]
    }

    /// The quote to show under the card: one that joins the two currencies, else the first saved.
    public static func footerQuote(from: String, to destination: String, quotes: [RateQuote]) -> RateQuote? {
        quotes.first { Set([$0.pair.base, $0.pair.quote]) == Set([from, destination]) } ?? quotes.first
    }

    /// "USD/RUB 81.42 ▲0.3%".
    public static func line(for quote: RateQuote, locale: Locale = .current) -> String {
        let arrow = quote.isUp ? "▲" : "▼"
        let share = Format.signedPercent(quote.changeShare, locale: locale).dropFirst()
        return "\(quote.pair.id) \(Format.exchangeRate(quote.value, locale: locale)) \(arrow)\(share)"
    }

    /// "CBR / ECB": who published the saved rates.
    public static func sources(_ quotes: [RateQuote]) -> String {
        let present = Set(quotes.map(\.source))
        return RateSource.allCases.filter(present.contains).map(name).joined(separator: " / ")
    }

    private static func name(_ source: RateSource) -> String {
        switch source {
        case .cbr: "CBR"
        case .frankfurter: "ECB"
        case .coinGecko: "CoinGecko"
        }
    }
}

/// What the card has chosen: a category and the two units, kept in the module's options.
public struct ConverterSelection: Equatable, Sendable {
    public static let categoryKey = "converter.category"
    public static let fromKey = "converter.from"
    public static let targetKey = "converter.to"

    public var category = ConverterCategory.temperature
    public var from = "c"
    public var target = "f"

    public init() {}

    /// Anything unknown or not in its category falls back to the category's usual pair.
    public init(options: [String: String]) {
        category = options[Self.categoryKey].flatMap(ConverterCategory.init(rawValue:)) ?? .temperature
        let usual = category.defaultPair
        from = usual.from
        target = usual.to
        if category == .currency {
            from = options[Self.fromKey] ?? usual.from
            target = options[Self.targetKey] ?? usual.to
        } else {
            let units = category.unitIDs
            from = options[Self.fromKey].flatMap { units.contains($0) ? $0 : nil } ?? usual.from
            target = options[Self.targetKey].flatMap { units.contains($0) ? $0 : nil } ?? usual.to
        }
    }

    public func write(to options: inout [String: String]) {
        options[Self.categoryKey] = category == .temperature ? nil : category.rawValue
        let usual = category.defaultPair
        options[Self.fromKey] = from == usual.from ? nil : from
        options[Self.targetKey] = target == usual.to ? nil : target
    }

    public func choosing(_ new: ConverterCategory) -> ConverterSelection {
        var selection = ConverterSelection()
        selection.category = new
        selection.from = new.defaultPair.from
        selection.target = new.defaultPair.to
        return selection
    }

    /// The currencies are the ones in the saved rates: a currency that is not among them gives way to one that is.
    public func resolved(currencies: [String]) -> ConverterSelection {
        guard category == .currency, let first = currencies.first else { return self }
        var selection = self
        if !currencies.contains(from) { selection.from = first }
        if !currencies.contains(target) { selection.target = currencies.dropFirst().first ?? first }
        return selection
    }

    public func swapped() -> ConverterSelection {
        var selection = self
        selection.from = target
        selection.target = from
        return selection
    }
}
