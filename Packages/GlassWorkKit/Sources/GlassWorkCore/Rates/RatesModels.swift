import Foundation

/// Who publishes a rate. Each of these works without a key.
public enum RateSource: String, Codable, Sendable, CaseIterable {
    case cbr, frankfurter, coinGecko

    private static let crypto: Set<String> = ["BTC", "ETH"]
    private static let cryptoQuotes: Set<String> = ["USD", "EUR", "RUB"]
    private static let cbrCurrencies: Set<String> = [
        "AED", "AMD", "AUD", "AZN", "BDT", "BHD", "BOB", "BRL", "BYN", "CAD", "CHF", "CNY", "CUP", "CZK",
        "DKK", "DZD", "EGP", "ETB", "EUR", "GBP", "GEL", "HKD", "HUF", "IDR", "INR", "IRR", "JPY", "KGS",
        "KRW", "KZT", "MDL", "MMK", "MNT", "NGN", "NOK", "NZD", "OMR", "PLN", "QAR", "RON", "RSD", "SAR",
        "SEK", "SGD", "THB", "TJS", "TMT", "TRY", "UAH", "USD", "UZS", "VND", "XDR", "ZAR",
    ]
    private static let frankfurterCurrencies: Set<String> = [
        "AUD", "BRL", "CAD", "CHF", "CNY", "CZK", "DKK", "EUR", "GBP", "HKD", "HUF", "IDR", "ILS", "INR",
        "ISK", "JPY", "KRW", "MXN", "MYR", "NOK", "NZD", "PHP", "PLN", "RON", "SEK", "SGD", "THB", "TRY",
        "USD", "ZAR",
    ]

    /// How often this service is asked. Owner's table (2026-11-16): the central bank sets its rates once a day,
    /// crypto moves all the time.
    public var refreshInterval: TimeInterval {
        switch self {
        case .cbr: 60 * 60
        case .coinGecko: 15 * 60
        case .frankfurter: RefreshSchedule.interval
        }
    }

    /// Every currency some service can price, crypto first, for choosing a pair. The rouble is there as a quote
    /// only: the Bank of Russia publishes every other currency in it.
    public static let currencies: [String] = {
        let fiat = cbrCurrencies.union(frankfurterCurrencies).union(["RUB"]).sorted()
        return crypto.sorted() + fiat
    }()

    /// The one service that can answer for a pair, or nil when none can. The ECB does not publish RUB.
    public static func route(_ pair: RatePair) -> RateSource? {
        if crypto.contains(pair.base) {
            return cryptoQuotes.contains(pair.quote) ? .coinGecko : nil
        }
        if pair.quote == "RUB" {
            return cbrCurrencies.contains(pair.base) ? .cbr : nil
        }
        let isKnown = frankfurterCurrencies.contains(pair.base) && frankfurterCurrencies.contains(pair.quote)
        return isKnown && pair.base != pair.quote ? .frankfurter : nil
    }
}

public struct RatePair: Codable, Sendable, Equatable, Hashable, Identifiable {
    public var base: String
    public var quote: String

    public init(base: String, quote: String) {
        self.base = base
        self.quote = quote
    }

    /// Reads "usd/rub", "USD RUB" or "USDRUB".
    public init?(parsing text: String) {
        let letters = text.uppercased().filter(\.isLetter)
        guard letters.count == 6, letters.allSatisfy(\.isASCII) else { return nil }
        self.init(base: String(letters.prefix(3)), quote: String(letters.suffix(3)))
    }

    public var id: String {
        "\(base)/\(quote)"
    }

    public var source: RateSource? {
        RateSource.route(self)
    }
}

public struct RatesSettings: Codable, Sendable, Equatable {
    public static let defaultPairs = [
        RatePair(base: "USD", quote: "RUB"), RatePair(base: "EUR", quote: "RUB"),
        RatePair(base: "EUR", quote: "USD"), RatePair(base: "BTC", quote: "USD"),
        RatePair(base: "ETH", quote: "USD"),
    ]

    public var pairs = RatesSettings.defaultPairs
    /// The pair shown in the menu bar. Falls back to the first one.
    public var barPair: RatePair?
    /// Draws the day change in the bar's own color instead of green and red.
    public var isMonochrome = false
    /// Fixed decimals for every rate; nil keeps the automatic rule (big numbers lose theirs).
    public var decimalPlaces: Int?
    public static let decimalChoices = [2, 4]
    public var baseCurrency = "USD"
    public var pairDecimals: [String: Int] = [:]
    public var changeMode = RateChangeMode.automatic
    public var sparklinePeriod = RateHistoryPeriod.available
    public var showsFlags = false

    public func digits(for pair: RatePair) -> Int? {
        if let value = pairDecimals[pair.id] { return value == 0 ? nil : min(max(value, 0), 8) }
        return decimalPlaces.map { min(max($0, 0), 8) }
    }

    public func ordered(_ quotes: [RateQuote]) -> [RateQuote] {
        pairs.compactMap { pair in quotes.first { $0.pair == pair } }
    }

    public mutating func move(from offsets: IndexSet, to destination: Int) {
        let moving = offsets.sorted().compactMap { pairs.indices.contains($0) ? pairs[$0] : nil }
        let remaining = pairs.enumerated().filter { !offsets.contains($0.offset) }.map(\.element)
        let target = min(max(destination - offsets.filter { $0 < destination }.count, 0), remaining.count)
        pairs = Array(remaining.prefix(target)) + moving + Array(remaining.dropFirst(target))
    }

    public init() {}

    public var shownPair: RatePair? {
        barPair.flatMap { pairs.contains($0) ? $0 : nil } ?? pairs.first
    }

    /// Adds a pair at the end. Refuses one that is on the list or that no service can price.
    @discardableResult
    public mutating func add(_ pair: RatePair) -> Bool {
        guard pair.source != nil, !pairs.contains(pair) else { return false }
        pairs.append(pair)
        return true
    }

    /// Takes a pair off the list. The menu bar goes back to the first pair when it showed this one.
    public mutating func remove(_ pair: RatePair) {
        pairs.removeAll { $0 == pair }
        pairDecimals.removeValue(forKey: pair.id)
        if barPair == pair {
            barPair = nil
        }
    }

    /// Moves a pair one place up (`offset` -1) or down (+1); at either end it stays.
    public mutating func move(_ pair: RatePair, by offset: Int) {
        guard let index = pairs.firstIndex(of: pair), pairs.indices.contains(index + offset) else { return }
        pairs.swapAt(index, index + offset)
    }

    private enum CodingKeys: String, CodingKey {
        case pairs, barPair, isMonochrome, decimalPlaces
        case baseCurrency, pairDecimals, changeMode, sparklinePeriod, showsFlags
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        pairs = try container.decodeIfPresent([RatePair].self, forKey: .pairs) ?? Self.defaultPairs
        barPair = try container.decodeIfPresent(RatePair.self, forKey: .barPair)
        isMonochrome = try container.decodeIfPresent(Bool.self, forKey: .isMonochrome) ?? false
        decimalPlaces = try container.decodeIfPresent(Int.self, forKey: .decimalPlaces)
        baseCurrency = try container.decodeIfPresent(String.self, forKey: .baseCurrency) ?? "USD"
        pairDecimals = try container.decodeIfPresent([String: Int].self, forKey: .pairDecimals) ?? [:]
        changeMode = try container.decodeIfPresent(RateChangeMode.self, forKey: .changeMode) ?? .automatic
        sparklinePeriod = try container.decodeIfPresent(RateHistoryPeriod.self, forKey: .sparklinePeriod) ?? .available
        showsFlags = try container.decodeIfPresent(Bool.self, forKey: .showsFlags) ?? false
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(pairs, forKey: .pairs)
        try container.encode(barPair, forKey: .barPair)
        try container.encode(decimalPlaces, forKey: .decimalPlaces)
        try container.encode(isMonochrome, forKey: .isMonochrome)
        try container.encode(baseCurrency, forKey: .baseCurrency)
        try container.encode(pairDecimals, forKey: .pairDecimals)
        try container.encode(changeMode, forKey: .changeMode)
        try container.encode(sparklinePeriod, forKey: .sparklinePeriod)
        try container.encode(showsFlags, forKey: .showsFlags)
    }
}

public struct RatePoint: Codable, Sendable, Equatable {
    public var date: Date
    public var value: Double

    public init(date: Date, value: Double) {
        self.date = date
        self.value = value
    }
}

public struct RateQuote: Codable, Sendable, Equatable, Identifiable {
    public var pair: RatePair
    public var source: RateSource
    public var value: Double
    /// Difference from the previous published value: yesterday's, or 24 hours ago for crypto.
    public var change: Double
    public var history: [RatePoint]
    /// When the source published this value.
    public var date: Date

    public init(pair: RatePair, source: RateSource, value: Double, change: Double, history: [RatePoint], date: Date) {
        self.pair = pair
        self.source = source
        self.value = value
        self.change = change
        self.history = history
        self.date = date
    }

    public var id: String {
        pair.id
    }

    /// Change as a share of the previous value, so 0.003 reads as +0.3%.
    public var changeShare: Double {
        let previous = value - change
        return previous == 0 ? 0 : change / previous
    }

    public var isUp: Bool {
        change >= 0
    }

    /// Change of each point against the previous published day, as a share of that day's value, for the chart's
    /// hover readout. A point with no day before it is NaN. A crypto history can hold several points per day,
    /// so the point to compare with is the last one at least a day earlier.
    public var dayChanges: [History<Double>.Point] {
        let points = history.sorted { $0.date < $1.date }
        return points.map { point in
            let cutoff = point.date.addingTimeInterval(-Self.day + Self.tolerance)
            guard let previous = points.last(where: { $0.date <= cutoff }), previous.value != 0 else {
                return History<Double>.Point(date: point.date, value: .nan)
            }
            return History<Double>.Point(date: point.date, value: (point.value - previous.value) / previous.value)
        }
    }

    private static let day: TimeInterval = 86400
    /// A source that publishes an hour early still counts as a day later.
    private static let tolerance: TimeInterval = 3600
}

/// What the app keeps for the stale state, and what a widget can read later.
public struct RatesSnapshot: Codable, Sendable, Equatable {
    public static let key = "rates"

    public var quotes: [RateQuote] = []
    /// Published days never change, so only the missing ones are ever downloaded.
    public var cbrDays: [CBRDay] = []
    public var updatedAt: Date?

    public init(quotes: [RateQuote] = [], cbrDays: [CBRDay] = [], updatedAt: Date? = nil) {
        self.quotes = Self.unique(quotes)
        self.cbrDays = cbrDays
        self.updatedAt = updatedAt
    }

    private enum CodingKeys: String, CodingKey {
        case quotes, cbrDays, updatedAt
    }

    private struct QuoteIdentity: Decodable {
        var pair: RatePair
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        var saved = try container.nestedUnkeyedContainer(forKey: .quotes)
        quotes = try Self.decodeQuotes(from: &saved)
        cbrDays = try container.decodeIfPresent([CBRDay].self, forKey: .cbrDays) ?? []
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt)
    }

    /// Old snapshots may contain many copies of a pair. Keep the first, which `quote(for:)` displayed.
    static func unique(_ quotes: [RateQuote]) -> [RateQuote] {
        var seen: Set<RatePair> = []
        for quote in quotes where !seen.insert(quote.pair).inserted {
            seen.removeAll(keepingCapacity: true)
            return quotes.filter { seen.insert($0.pair).inserted }
        }
        return quotes
    }

    /// Decode one quote at a time so duplicate histories never accumulate in the restored model.
    static func decodeQuotes(from container: inout any UnkeyedDecodingContainer) throws -> [RateQuote] {
        var seen: Set<RatePair> = []
        var quotes: [RateQuote] = []
        while !container.isAtEnd {
            let decoder = try container.superDecoder()
            let pair = try QuoteIdentity(from: decoder).pair
            if seen.insert(pair).inserted {
                try quotes.append(RateQuote(from: decoder))
            }
        }
        return quotes
    }

    public func quote(for pair: RatePair) -> RateQuote? {
        quotes.first { $0.pair == pair }
    }
}

public extension Format {
    /// Big numbers lose their decimals, small ones keep four: 68,420 · 81.42 · 1.1558.
    static func exchangeRate(
        _ value: Double,
        digits: Int? = nil,
        locale: Locale = RegionalFormat.numberLocale
    ) -> String {
        value.formatted(.number.precision(.fractionLength(digits ?? rateDigits(value))).locale(locale))
    }

    /// Uses the digits of the rate itself, so a change lines up with the value above it.
    static func exchangeRateChange(
        _ change: Double,
        of value: Double,
        digits: Int? = nil,
        locale: Locale = RegionalFormat.numberLocale
    ) -> String {
        abs(change).formatted(.number.precision(.fractionLength(digits ?? rateDigits(value))).locale(locale))
    }

    static func signedPercent(_ share: Double, locale: Locale = RegionalFormat.numberLocale) -> String {
        let text = abs(share * 100).formatted(.number.precision(.fractionLength(1)).locale(locale))
        return "\(share < 0 ? "−" : "+")\(text)%"
    }

    private static func rateDigits(_ value: Double) -> Int {
        switch abs(value) {
        case 1000...: 0
        case 10...: 2
        default: 4
        }
    }
}
