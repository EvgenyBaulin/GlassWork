import Foundation

/// Remembers, across a crash or a restart of the helper, that it left charging paused.
public protocol ChargeHoldMarker: AnyObject {
    var isSet: Bool { get }
    /// True when the mark is now as asked.
    @discardableResult
    func set(_ isSet: Bool) -> Bool
}

/// For tests, and for a helper that cannot write its marker file.
public final class MemoryChargeHoldMarker: ChargeHoldMarker {
    public private(set) var isSet = false

    public init(isSet: Bool = false) {
        self.isSet = isSet
    }

    /// Tests flip this to see a hold refused when the mark cannot be kept.
    public var fails = false

    @discardableResult
    public func set(_ isSet: Bool) -> Bool {
        guard !fails else { return false }
        self.isSet = isSet
        return true
    }
}

/// An empty file whose presence is the mark. Only root can write where the helper keeps it.
public final class FileChargeHoldMarker: ChargeHoldMarker {
    private let url: URL

    public init(url: URL) {
        self.url = url
    }

    public var isSet: Bool {
        FileManager.default.fileExists(atPath: url.path(percentEncoded: false))
    }

    @discardableResult
    public func set(_ isSet: Bool) -> Bool {
        if isSet {
            return FileManager.default.createFile(atPath: url.path(percentEncoded: false), contents: nil)
        }
        try? FileManager.default.removeItem(at: url)
        return !self.isSet
    }
}

/// Carries out charging commands in the helper. Not thread-safe: the daemon calls it from one serial queue.
///
/// It writes only the keys `ChargeCapabilities` found, and only the fixed values below. Nothing it is sent
/// becomes a byte in the SMC: a request is two yes-or-no answers.
public final class ChargeHelperService {
    /// Every write the helper may ever make for charging: the key and the bytes for each position.
    private static let values: [String: (normal: [UInt8], changed: [UInt8])] = [
        "CHTE": ([0, 0, 0, 0], [1, 0, 0, 0]),
        "CH0B": ([0], [2]),
        "CH0C": ([0], [2]),
        "CHIE": ([0], [8]),
        "CH0I": ([0], [1]),
    ]

    /// How long the helper waits for the app before it restores a held battery by itself. Running from the
    /// battery while plugged in gets the fan watchdog's 10 s. A paused charge only keeps the battery where it
    /// is, so it may last through a night's sleep, and a longer sleep ends it at the next wake.
    public static func silenceLimit(for output: ChargeOutput) -> TimeInterval {
        output.adapterOn ? 24 * 60 * 60 : FanWatchdog.timeout
    }

    /// True for exactly the writes listed above. The SMC writer checks this before anything reaches the driver.
    public static func isAllowedWrite(_ key: String, bytes: [UInt8]) -> Bool {
        guard let value = values[key] else { return false }
        return bytes == value.normal || bytes == value.changed
    }

    public let capabilities: ChargeCapabilities
    private let smc: FanSMCAccess
    private let marker: ChargeHoldMarker
    private let attempts: Int
    private let pause: (TimeInterval) -> Void

    public init(
        smc: FanSMCAccess,
        marker: ChargeHoldMarker = MemoryChargeHoldMarker(),
        attempts: Int = 3,
        pause: @escaping (TimeInterval) -> Void = { Thread.sleep(forTimeInterval: $0) }
    ) {
        self.smc = smc
        self.marker = marker
        self.attempts = max(attempts, 1)
        self.pause = pause
        capabilities = ChargeCapabilities.probe { smc.read($0) }
    }

    private var chargeKeys: [String] {
        switch capabilities.chargeSwitch {
        case .chte: ["CHTE"]
        case .ch0b: ["CH0B", "CH0C"]
        case nil: []
        }
    }

    private var adapterKeys: [String] {
        switch capabilities.adapterSwitch {
        case .chie: ["CHIE"]
        case .ch0i: ["CH0I"]
        case nil: []
        }
    }

    /// The helper paused charging or disconnected the adapter, and has not put it back yet.
    public var wasLeftHeld: Bool {
        marker.isSet
    }

    /// Whether any switch the helper knows is away from normal, whoever moved it.
    public var isHeld: Bool {
        (chargeKeys + adapterKeys).contains { key in
            smc.read(key).map { $0.bytes != Self.values[key]?.normal } ?? false
        }
    }

    /// Returns true when the switches are now where they were asked to be. A request this Mac cannot carry
    /// out changes nothing.
    @discardableResult
    public func apply(_ output: ChargeOutput) -> Bool {
        if !output.allowsCharging, chargeKeys.isEmpty { return false }
        if !output.adapterOn, adapterKeys.isEmpty { return false }
        // Marked before the write: a crash halfway must still be undone at the next start. Without the mark
        // a restart could not know to undo it, so nothing is held.
        if !output.isNormal, !marker.set(true) {
            return false
        }
        // The adapter goes back on first, so the Mac is never left on battery with charging paused.
        let adapter = set(adapterKeys, changed: !output.adapterOn)
        let charge = set(chargeKeys, changed: !output.allowsCharging)
        let succeeded = adapter && charge
        if succeeded, output.isNormal {
            marker.set(false)
        }
        return succeeded
    }

    /// Puts the adapter back on and leaves a paused charge as it is, for a Mac about to sleep.
    @discardableResult
    public func reconnectAdapter() -> Bool {
        set(adapterKeys, changed: false)
    }

    /// Puts every switch back to normal. Writes nothing that is already normal.
    ///
    /// Keys are read again here: a read that failed when the helper started must not hide a held switch.
    /// A switch found at launch that cannot be read now counts as not restored.
    @discardableResult
    public func restoreNormal() -> Bool {
        func present(_ keys: [String]) -> [String] {
            keys.filter { key in smc.read(key)?.bytes.count == Self.values[key]?.normal.count }
        }
        let adapterNow = present(["CHIE", "CH0I"])
        let chargeNow = present(["CHTE", "CH0B", "CH0C"])
        let lost = (adapterKeys + chargeKeys).contains { !(adapterNow + chargeNow).contains($0) }
        // Both are tried even when one fails: half of normal is better than none.
        let adapter = set(Array(Set(adapterKeys + adapterNow)).sorted(), changed: false)
        let charge = set(Array(Set(chargeKeys + chargeNow)).sorted(), changed: false)
        let succeeded = adapter && charge && !lost
        if succeeded {
            marker.set(false)
        }
        return succeeded
    }

    private func set(_ keys: [String], changed: Bool) -> Bool {
        keys.map { key in
            guard let value = Self.values[key] else { return false }
            return writeConfirmed(key, bytes: changed ? value.changed : value.normal)
        }.allSatisfy(\.self)
    }

    /// The SMC can accept a write and keep the old value, so only the readback counts.
    private func writeConfirmed(_ key: String, bytes: [UInt8]) -> Bool {
        if smc.read(key)?.bytes == bytes {
            return true
        }
        for attempt in 0 ..< attempts {
            if smc.write(key, bytes: bytes), smc.read(key)?.bytes == bytes {
                return true
            }
            if attempt < attempts - 1 {
                pause(0.1)
            }
        }
        return false
    }
}
