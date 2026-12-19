import Foundation

/// Why the battery is or is not charging, for the panel and Settings.
public enum ChargeStatus: Sendable, Equatable {
    case onBattery
    case charging
    case full
    /// GlassWork paused charging at its limit.
    case heldAtLimit(Int)
    /// GlassWork lets the charge drift down; charging starts again at `resume`.
    case sailing(resume: Int)
    case heatPaused(celsius: Double)
    case toppingUp
    case discharging(limit: Int)
    /// macOS holds the charge at its own limit (System Settings › Battery, or Optimized Battery Charging).
    case heldBySystem(limit: Int)
    /// macOS put charging on hold and will finish later, as Optimized Battery Charging does.
    case systemWillFinishLater
    /// Plugged in, not charging, and nobody says why.
    case notCharging

    /// The charger sets this bit while a charge limit holds the battery. Seen with macOS's own limit on
    /// macOS 26 and 27. Apple does not document the field; Optimized Battery Charging, a limit that ends
    /// later, is taken to set it too.
    public static let limitHoldBit = 1 << 24
    /// The charger sets this bit when no adapter is connected.
    public static let noAdapterBit = 1 << 7

    /// GlassWork's own activity comes first: it knows why it paused. Then what the Mac reports.
    public static func classify(
        battery: BatterySample,
        activity: ChargeActivity = .idle,
        systemLimit: Int? = nil
    ) -> ChargeStatus {
        switch activity {
        case let .discharging(limit): return .discharging(limit: limit)
        case let .heatPaused(celsius): return .heatPaused(celsius: celsius)
        case let .holding(limit): return .heldAtLimit(limit)
        case let .sailing(resume): return .sailing(resume: resume)
        case .toppingUp where battery.isCharging: return .toppingUp
        case .idle, .charging, .toppingUp: break
        }
        let reason = battery.notChargingReason ?? 0
        let isPluggedIn = battery.isOnAC || battery.isAdapterConnected == true
        guard isPluggedIn, reason & noAdapterBit == 0 else { return .onBattery }
        if battery.isCharging {
            return activity == .toppingUp ? .toppingUp : .charging
        }
        if battery.percent >= 100 || battery.isCharged == true {
            return .full
        }
        if reason & limitHoldBit != 0 {
            // macOS's limit reads as the level the battery sits at; anything else is a hold that ends later.
            if let systemLimit, battery.percent >= systemLimit - 1 {
                return .heldBySystem(limit: systemLimit)
            }
            return .systemWillFinishLater
        }
        return .notCharging
    }
}
