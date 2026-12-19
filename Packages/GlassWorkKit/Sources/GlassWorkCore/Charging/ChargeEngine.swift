import Foundation

/// What the helper is asked to keep: whether the battery may charge, and whether the adapter powers the Mac.
public struct ChargeOutput: Sendable, Equatable {
    public var allowsCharging: Bool
    public var adapterOn: Bool

    public init(allowsCharging: Bool, adapterOn: Bool) {
        self.allowsCharging = allowsCharging
        self.adapterOn = adapterOn
    }

    /// How a Mac charges without GlassWork.
    public static let normal = ChargeOutput(allowsCharging: true, adapterOn: true)

    public var isNormal: Bool {
        self == .normal
    }
}

/// What GlassWork is doing to the battery right now.
public enum ChargeActivity: Sendable, Equatable {
    /// Not managing: the limit is off, the Mac cannot do it, or it runs from the battery.
    case idle
    /// Below the limit, charging as usual.
    case charging(limit: Int)
    /// At or above the limit, charging paused.
    case holding(limit: Int)
    /// Below the limit but above where charging starts again.
    case sailing(resume: Int)
    case heatPaused(celsius: Double)
    case toppingUp
    case discharging(limit: Int)

    /// True while GlassWork keeps the battery from charging as it otherwise would.
    public var isHolding: Bool {
        switch self {
        case .holding, .sailing, .heatPaused, .discharging: true
        case .idle, .charging, .toppingUp: false
        }
    }
}

/// What the engine looks at on every step.
public struct ChargeInput: Sendable {
    /// Charge in percent; nil when there is no battery reading.
    public var percent: Int?
    /// An adapter is connected, whether or not it powers the Mac right now.
    public var isPluggedIn: Bool
    public var celsius: Double?
    /// macOS counts the battery as charged, which can be short of 100 %.
    public var isFull: Bool
    /// The battery takes charge right now; nil when unknown. Tells a paused battery from a charging one
    /// when the engine has no history, after a restart.
    public var isCharging: Bool?
    public var settings: ChargingSettings
    public var capabilities: ChargeCapabilities

    public init(
        percent: Int?,
        isPluggedIn: Bool,
        celsius: Double?,
        isFull: Bool = false,
        isCharging: Bool? = nil,
        settings: ChargingSettings,
        capabilities: ChargeCapabilities
    ) {
        self.percent = percent
        self.isPluggedIn = isPluggedIn
        self.celsius = celsius
        self.isFull = isFull
        self.isCharging = isCharging
        self.settings = settings
        self.capabilities = capabilities
    }
}

/// Decides how the battery should charge. Pure: readings come in, a switch position comes out.
public struct ChargeEngine: Sendable {
    public private(set) var activity = ChargeActivity.idle
    public private(set) var output = ChargeOutput.normal
    public private(set) var isToppingUp = false
    public private(set) var isDischarging = false
    /// Reached the limit and has not yet drifted down to where charging starts again.
    /// Nil until known: after a start, a reset or a sleep the engine reads it from the battery.
    private var isAtLimit: Bool?
    private var isHot = false

    public init() {}

    /// Charges to 100 % once. Ends by itself at full, or when the limit is turned off.
    public mutating func startTopUp() {
        isToppingUp = true
        isDischarging = false
    }

    public mutating func stopTopUp() {
        isToppingUp = false
    }

    /// Runs from the battery down to the limit. Ends by itself there.
    public mutating func startDischarge() {
        isDischarging = true
        isToppingUp = false
    }

    public mutating func stopDischarge() {
        isDischarging = false
    }

    /// Forgets everything, for a helper that went away: it has already restored normal charging.
    public mutating func reset() {
        self = ChargeEngine()
    }

    public mutating func step(_ input: ChargeInput) -> ChargeOutput {
        let settings = input.settings
        let capabilities = input.capabilities
        guard settings.isEnabled, capabilities.canLimit, let percent = input.percent else {
            reset()
            return output
        }
        let limit = settings.clampedLimit
        if !settings.isTopUpEnabled || percent >= 100 || input.isFull {
            isToppingUp = false
        }
        if !settings.isDischargeEnabled || !capabilities.canDischarge || percent <= limit {
            isDischarging = false
        }
        updateHeat(input.celsius, settings: settings)
        let isWaiting = ChargeHysteresis.isWaiting(
            previous: isAtLimit,
            percent: percent,
            limit: limit,
            resume: settings.resumePercent,
            isChargingNow: input.isPluggedIn ? input.isCharging : nil
        )
        isAtLimit = isWaiting
        // With the adapter disconnected by GlassWork the Mac may report that nothing is plugged in.
        guard input.isPluggedIn || !output.adapterOn else {
            // Unplugged: one-off actions end, so plugging in later does not resume them unasked.
            isToppingUp = false
            isDischarging = false
            activity = .idle
            output = .normal
            return output
        }
        let paused = ChargeOutput(
            allowsCharging: capabilities.chargeSwitch == nil,
            adapterOn: capabilities.chargeSwitch != nil
        )
        if isDischarging {
            activity = .discharging(limit: limit)
            output = ChargeOutput(allowsCharging: true, adapterOn: false)
        } else if isHot, !capabilities.holdsOnBattery || percent > ChargingSettings.limitRange.lowerBound {
            // Without a charge switch a pause runs from the battery, so it stops at the lowest limit.
            activity = .heatPaused(celsius: settings.clampedHeatCelsius)
            output = paused
        } else if isToppingUp {
            activity = .toppingUp
            output = .normal
        } else if isWaiting {
            activity = percent < limit ? .sailing(resume: settings.resumePercent) : .holding(limit: limit)
            output = paused
        } else {
            activity = .charging(limit: limit)
            output = .normal
        }
        return output
    }

    /// Before sleep: discharging always ends, and a paused charge stays only when the user asked for it.
    public mutating func willSleep(settings: ChargingSettings, capabilities: ChargeCapabilities) -> ChargeOutput {
        isDischarging = false
        let keepsPause = settings.keepsLimitDuringSleep && capabilities.canKeepLimitDuringSleep
            && !output.allowsCharging
        output = keepsPause ? ChargeOutput(allowsCharging: false, adapterOn: true) : .normal
        if !keepsPause {
            activity = .idle
            isAtLimit = nil
        }
        return output
    }

    /// Unknown temperature keeps the last decision: a lost reading is no reason to start or stop.
    private mutating func updateHeat(_ celsius: Double?, settings: ChargingSettings) {
        guard settings.isHeatProtectionEnabled else {
            isHot = false
            return
        }
        guard let celsius, celsius.isFinite else { return }
        let threshold = settings.clampedHeatCelsius
        if celsius >= threshold {
            isHot = true
        } else if celsius <= threshold - ChargingSettings.heatHysteresis {
            isHot = false
        }
    }
}
