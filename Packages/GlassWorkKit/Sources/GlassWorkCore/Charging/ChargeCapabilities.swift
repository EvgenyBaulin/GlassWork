import Foundation

/// Which charging switches this Mac's SMC has. Firmware decides, so they are read, never assumed.
///
/// Apple silicon has two kinds of switch. One pauses charging while the adapter keeps powering the Mac;
/// the other disconnects the adapter, so the Mac runs from its battery while still plugged in.
public struct ChargeCapabilities: Sendable, Equatable {
    public enum ChargeSwitch: String, Sendable, Equatable {
        /// `CHTE`, four bytes: newer firmware.
        case chte
        /// `CH0B` and `CH0C`, one byte each: older firmware.
        case ch0b
    }

    public enum AdapterSwitch: String, Sendable, Equatable {
        /// `CHIE`, one byte: newer firmware.
        case chie
        /// `CH0I`, one byte: older firmware.
        case ch0i
    }

    public var chargeSwitch: ChargeSwitch?
    public var adapterSwitch: AdapterSwitch?
    /// macOS's own charge limit in percent, while it holds the battery below full (`CHLT`).
    public var systemLimit: Int?

    public init(chargeSwitch: ChargeSwitch? = nil, adapterSwitch: AdapterSwitch? = nil, systemLimit: Int? = nil) {
        self.chargeSwitch = chargeSwitch
        self.adapterSwitch = adapterSwitch
        self.systemLimit = systemLimit
    }

    /// A Mac with neither switch, or one that could not be read.
    public static let none = ChargeCapabilities()

    /// Reads which keys exist. Only reads: nothing here can change the battery.
    public static func probe(_ read: (String) -> SMCClient.Value?) -> ChargeCapabilities {
        func has(_ key: String, size: Int) -> Bool {
            read(key)?.bytes.count == size
        }
        var result = ChargeCapabilities()
        if has("CHTE", size: 4) {
            result.chargeSwitch = .chte
        } else if has("CH0B", size: 1), has("CH0C", size: 1) {
            result.chargeSwitch = .ch0b
        }
        if has("CHIE", size: 1) {
            result.adapterSwitch = .chie
        } else if has("CH0I", size: 1) {
            result.adapterSwitch = .ch0i
        }
        result.systemLimit = read("CHLT").flatMap { systemLimit(fromCHLT: $0.bytes) }
        return result
    }

    /// The first byte of `CHLT` is the percentage macOS charges to. 100, or anything odd, means no limit.
    static func systemLimit(fromCHLT bytes: [UInt8]) -> Int? {
        guard let first = bytes.first, (50 ... 99).contains(first) else { return nil }
        return Int(first)
    }

    /// The limit works with either switch.
    public var canLimit: Bool {
        chargeSwitch != nil || adapterSwitch != nil
    }

    public var canDischarge: Bool {
        adapterSwitch != nil
    }

    /// Without a charge switch the limit is held by running from the battery, then charging back up.
    public var holdsOnBattery: Bool {
        chargeSwitch == nil && adapterSwitch != nil
    }

    /// Only a paused charge can be left in place through sleep; a disconnected adapter would drain the battery.
    public var canKeepLimitDuringSleep: Bool {
        chargeSwitch != nil
    }
}
