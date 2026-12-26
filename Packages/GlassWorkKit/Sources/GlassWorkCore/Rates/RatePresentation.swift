import Foundation

/// Automatic preserves the existing surface defaults: both in the panel, percent in compact views.
public enum RateChangeMode: String, Codable, Sendable, CaseIterable {
    case automatic, percent, absolute, hidden
}

/// The current services provide at least a week. No monthly option is advertised without monthly data.
public enum RateHistoryPeriod: String, Codable, Sendable, CaseIterable {
    case available, day, week

    public var seconds: TimeInterval? {
        switch self {
        case .available: nil
        case .day: 86400
        case .week: 7 * 86400
        }
    }
}

public extension RatesSettings {
    func history(of quote: RateQuote) -> [RatePoint] {
        guard let seconds = sparklinePeriod.seconds, let end = quote.history.last?.date else { return quote.history }
        return quote.history.filter { $0.date >= end.addingTimeInterval(-seconds) }
    }

    func changeText(_ quote: RateQuote, compact: Bool = true, locale: Locale = RegionalFormat.numberLocale) -> String? {
        let amount = Format.exchangeRateChange(
            quote.change,
            of: quote.value,
            digits: digits(for: quote.pair),
            locale: locale
        )
        let signed = "\(quote.change < 0 ? "−" : "+")\(amount)"
        switch changeMode {
        case .hidden: return nil
        case .absolute: return signed
        case .percent: return Format.signedPercent(quote.changeShare, locale: locale)
        case .automatic:
            let percent = Format.signedPercent(quote.changeShare, locale: locale)
            return compact ? percent : "\(amount)  \(percent)"
        }
    }

    func title(for pair: RatePair) -> String {
        guard showsFlags else { return pair.id }
        let flags = [
            "USD": "🇺🇸",
            "EUR": "🇪🇺",
            "RUB": "🇷🇺",
            "GBP": "🇬🇧",
            "JPY": "🇯🇵",
            "CNY": "🇨🇳",
            "CHF": "🇨🇭",
            "CAD": "🇨🇦",
            "AUD": "🇦🇺",
            "INR": "🇮🇳",
            "TRY": "🇹🇷",
            "AED": "🇦🇪",
        ]
        let flag = flags[pair.base] ?? flags[pair.quote]
        return flag.map { "\($0) \(pair.id)" } ?? pair.id
    }
}
