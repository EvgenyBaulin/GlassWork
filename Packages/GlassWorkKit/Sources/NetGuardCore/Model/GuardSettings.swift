import Foundation

public struct GuardSettings: Codable, Equatable, Sendable {
    public var protectionEnabled = true
    public var allowedCountries: [String] = []
    public var mode: BlockMode = .blockListed
    public var rulesText = ""
    public var intervalAllowed = 30
    public var intervalBlocked = 5
    public var quickConfirmDelay = 2
    public var badChecksToBlock = 2
    public var goodChecksToUnblock = 2
    public var strictMode = true
    public var blockWhenUnknown = true
    public var sources: [IPSource] = IPSource.defaults
    public var hideIP = false
    public var tunnelWatch = true
    public var proxyWatch: ProxyEndpoint?
    /// `nil` disables the freshness check.
    public var freshnessSeconds: Int? = 60
    public var appAbsentPolicy: AppAbsentPolicy = .block
    public var launchAtLogin = true
    /// How often downloaded site lists are checked for changes, in minutes. See `listRefreshChoices`.
    public var listRefreshMinutes = GuardSettings.defaultListRefreshMinutes

    public static let defaultListRefreshMinutes = 60
    /// 1 min, 5 min, 30 min, 1 hour, 12 hours, 24 hours.
    public static let listRefreshChoices = [1, 5, 30, 60, 720, 1440]

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case protectionEnabled, allowedCountries, mode, rulesText, intervalAllowed, intervalBlocked
        case quickConfirmDelay, badChecksToBlock, goodChecksToUnblock, strictMode, blockWhenUnknown
        case sources, hideIP, tunnelWatch, proxyWatch, freshnessSeconds, appAbsentPolicy, launchAtLogin
        case listRefreshMinutes
    }

    /// Lenient: a missing or invalid value falls back to that field's default.
    public init(from decoder: Decoder) throws {
        self.init()
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func get<T: Decodable>(_ key: CodingKeys, _ current: T) -> T {
            (try? container.decodeIfPresent(T.self, forKey: key)) ?? current
        }
        protectionEnabled = get(.protectionEnabled, protectionEnabled)
        allowedCountries = get(.allowedCountries, allowedCountries)
        mode = get(.mode, mode)
        rulesText = get(.rulesText, rulesText)
        intervalAllowed = get(.intervalAllowed, intervalAllowed)
        intervalBlocked = get(.intervalBlocked, intervalBlocked)
        quickConfirmDelay = get(.quickConfirmDelay, quickConfirmDelay)
        badChecksToBlock = get(.badChecksToBlock, badChecksToBlock)
        goodChecksToUnblock = get(.goodChecksToUnblock, goodChecksToUnblock)
        strictMode = get(.strictMode, strictMode)
        blockWhenUnknown = get(.blockWhenUnknown, blockWhenUnknown)
        sources = get(.sources, sources)
        hideIP = get(.hideIP, hideIP)
        tunnelWatch = get(.tunnelWatch, tunnelWatch)
        proxyWatch = get(.proxyWatch, proxyWatch)
        appAbsentPolicy = get(.appAbsentPolicy, appAbsentPolicy)
        launchAtLogin = get(.launchAtLogin, launchAtLogin)
        let minutes = get(.listRefreshMinutes, listRefreshMinutes)
        listRefreshMinutes = Self.listRefreshChoices.contains(minutes) ? minutes : Self.defaultListRefreshMinutes
        // An explicit null means "freshness check off"; a missing key means default.
        if container.contains(.freshnessSeconds) {
            if (try? container.decodeNil(forKey: .freshnessSeconds)) == true {
                freshnessSeconds = nil
            } else {
                freshnessSeconds = (try? container.decode(Int.self, forKey: .freshnessSeconds)) ?? freshnessSeconds
            }
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(protectionEnabled, forKey: .protectionEnabled)
        try container.encode(allowedCountries, forKey: .allowedCountries)
        try container.encode(mode, forKey: .mode)
        try container.encode(rulesText, forKey: .rulesText)
        try container.encode(intervalAllowed, forKey: .intervalAllowed)
        try container.encode(intervalBlocked, forKey: .intervalBlocked)
        try container.encode(quickConfirmDelay, forKey: .quickConfirmDelay)
        try container.encode(badChecksToBlock, forKey: .badChecksToBlock)
        try container.encode(goodChecksToUnblock, forKey: .goodChecksToUnblock)
        try container.encode(strictMode, forKey: .strictMode)
        try container.encode(blockWhenUnknown, forKey: .blockWhenUnknown)
        try container.encode(sources, forKey: .sources)
        try container.encode(hideIP, forKey: .hideIP)
        try container.encode(tunnelWatch, forKey: .tunnelWatch)
        try container.encodeIfPresent(proxyWatch, forKey: .proxyWatch)
        try container.encode(freshnessSeconds, forKey: .freshnessSeconds) // explicit null when disabled
        try container.encode(appAbsentPolicy, forKey: .appAbsentPolicy)
        try container.encode(launchAtLogin, forKey: .launchAtLogin)
        try container.encode(listRefreshMinutes, forKey: .listRefreshMinutes)
    }

    /// Never throws: garbage yields defaults.
    public static func decode(_ data: Data) -> GuardSettings {
        (try? JSONDecoder().decode(GuardSettings.self, from: data)) ?? GuardSettings()
    }
}
