import Foundation

public struct GuardSettings: Codable, Equatable, Sendable {
    public var protectionEnabled = true
    public var allowedCountries: [String] = []
    public var mode: BlockMode = .blockListed
    public var rulesText = ""
    public var intervalAllowed = 30
    public var intervalBlocked = 5
    /// Delay of the confirming check while a pause is being lifted.
    public var quickConfirmDelay = 2
    /// Kept for the file format only: the first bad or unknown result pauses at once.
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
    /// Not stored: the settings file exists but could not be read, so protection stays on and pauses
    /// everything until the file is fixed or the settings are reset. Ordinary edits are refused.
    public var unreadable = false
    /// Not stored: protection is paused until then. The saved on/off choice stays as it is.
    public var pausedUntil: Date?
    /// With a system proxy set: accept the country seen through the proxy when the direct IPv4/IPv6 checks
    /// cannot connect at all (a network where only the proxy works). Off: the direct path must be confirmed
    /// too, so such a network stays paused. Direct answers must agree with the proxy either way.
    public var proxyOnlyNetwork = false
    /// How often downloaded site lists are checked for changes, in minutes. See `listRefreshChoices`.
    public var listRefreshMinutes = GuardSettings.defaultListRefreshMinutes

    public static let defaultListRefreshMinutes = 60
    /// 1 min, 5 min, 30 min, 1 hour, 12 hours, 24 hours.
    public static let listRefreshChoices = [1, 5, 30, 60, 720, 1440]

    public init() {}

    /// Bounds exposed by the UI and applied to file edits before timers are scheduled.
    public mutating func normalizeAdvanced() {
        intervalAllowed = min(300, max(5, intervalAllowed))
        intervalBlocked = min(60, max(1, intervalBlocked))
        quickConfirmDelay = min(10, max(1, quickConfirmDelay))
        goodChecksToUnblock = min(5, max(1, goodChecksToUnblock))
        freshnessSeconds = freshnessSeconds.map { min(600, max(15, $0)) }
    }

    /// Takes only what the advanced controls edit. Never assign a whole edited value instead: the one shown
    /// while protection is paused for a while says protection is off, and saving it would keep it off.
    public mutating func applyAdvanced(from edited: GuardSettings) {
        intervalAllowed = edited.intervalAllowed
        intervalBlocked = edited.intervalBlocked
        quickConfirmDelay = edited.quickConfirmDelay
        goodChecksToUnblock = edited.goodChecksToUnblock
        freshnessSeconds = edited.freshnessSeconds
        sources = edited.sources
    }

    /// What the protection switch shows. Without an allowed country there is nothing to protect against, so it
    /// is off whatever is stored.
    public var switchIsOn: Bool {
        unreadable || (protectionEnabled && !allowedCountries.isEmpty)
    }

    /// The first allowed country turns protection on; a later one leaves the switch as it is.
    public mutating func addCountry(_ code: String) {
        guard !allowedCountries.contains(code) else { return }
        if allowedCountries.isEmpty {
            protectionEnabled = true
        }
        allowedCountries.append(code)
    }

    /// Settings standing in for a file that exists but cannot be read.
    public static var unreadableFile: GuardSettings {
        var settings = GuardSettings()
        settings.unreadable = true
        return settings
    }

    private enum CodingKeys: String, CodingKey {
        case protectionEnabled, allowedCountries, mode, rulesText, intervalAllowed, intervalBlocked
        case quickConfirmDelay, badChecksToBlock, goodChecksToUnblock, strictMode, blockWhenUnknown
        case sources, hideIP, tunnelWatch, proxyWatch, freshnessSeconds, appAbsentPolicy, launchAtLogin
        case listRefreshMinutes, proxyOnlyNetwork
    }

    /// Decodes a stored file (new settings come from `init()`). Lenient for most fields: a missing or invalid
    /// value falls back to that field's default. A missing or invalid field that decides what is protected
    /// (on/off, countries, mode, rules) cannot be replaced by a default without opening traffic, so it marks
    /// the settings `unreadable`; every saved file has all four.
    public init(from decoder: Decoder) throws {
        self.init()
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func get<T: Decodable>(_ key: CodingKeys, _ current: T) -> T {
            (try? container.decodeIfPresent(T.self, forKey: key)) ?? current
        }
        var damaged = false
        func critical<T: Decodable>(_ key: CodingKeys, _ current: T) -> T {
            guard let value = try? container.decode(T.self, forKey: key) else {
                damaged = true
                return current
            }
            return value
        }
        protectionEnabled = critical(.protectionEnabled, protectionEnabled)
        allowedCountries = critical(.allowedCountries, allowedCountries)
        mode = critical(.mode, mode)
        rulesText = critical(.rulesText, rulesText)
        unreadable = damaged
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
        proxyOnlyNetwork = get(.proxyOnlyNetwork, proxyOnlyNetwork)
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
        normalizeAdvanced()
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
        try container.encode(proxyWatch, forKey: .proxyWatch)
        try container.encode(freshnessSeconds, forKey: .freshnessSeconds) // explicit null when disabled
        try container.encode(appAbsentPolicy, forKey: .appAbsentPolicy)
        try container.encode(launchAtLogin, forKey: .launchAtLogin)
        try container.encode(listRefreshMinutes, forKey: .listRefreshMinutes)
        try container.encode(proxyOnlyNetwork, forKey: .proxyOnlyNetwork)
    }

    /// Never throws: data that is not a settings object yields `unreadableFile`.
    public static func decode(_ data: Data) -> GuardSettings {
        (try? JSONDecoder().decode(GuardSettings.self, from: data)) ?? .unreadableFile
    }
}
