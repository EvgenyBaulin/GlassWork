import Foundation

public enum GuardState: Equatable, Sendable { case off, checking, allowed, blocked(BlockReason) }

public enum GuardEvent: Sendable {
    case started, checkCompleted(country: String?), networkChanged, didWake
    case tunnelLost, proxyDown, proxyRecovered, settingsChanged(GuardSettings)
}

public enum GuardEffect: Equatable, Sendable { case checkNow, scheduleCheck(after: Duration) }

/// Pure state machine: no timers, no I/O. The caller feeds events and executes effects.
public struct GuardStateMachine: Sendable {
    public private(set) var settings: GuardSettings
    public private(set) var state: GuardState
    public private(set) var lastGoodCheckAt: Date?

    private var goodCount = 0
    private var badCount = 0
    private var proxyIsDown = false

    public init(settings: GuardSettings) {
        self.settings = settings
        // Enabled settings still begin in `.off`; `.started` moves to `.checking`.
        state = .off
    }

    private static func isEnabled(_ settings: GuardSettings) -> Bool {
        settings.protectionEnabled && !settings.allowedCountries.isEmpty
    }

    public var trafficBlocked: Bool {
        switch state {
        case .off, .allowed: false
        case .checking: settings.strictMode
        case .blocked: true
        }
    }

    public mutating func handle(_ event: GuardEvent, now: Date) -> [GuardEffect] {
        if case let .settingsChanged(new) = event {
            return applySettings(new, now: now)
        }
        if state == .off {
            // The proxy fact must survive while inactive; everything else is ignored.
            switch event {
            case .proxyDown: proxyIsDown = true
            case .proxyRecovered: proxyIsDown = false
            case .started, .networkChanged, .didWake:
                if !Self.isEnabled(settings) {
                    return []
                }
            default: return []
            }
            if case .started = event {} else if case .networkChanged = event {} else if case .didWake = event {} else {
                return []
            }
        }

        switch event {
        case .started, .networkChanged, .didWake:
            resetCounters()
            if proxyIsDown {
                state = .blocked(.proxyDown)
            } else if case .blocked = state {} else {
                state = .checking
            }
            return [.checkNow]
        case let .checkCompleted(country):
            if state == .off {
                return []
            }
            return handleCheck(country, now: now)
        case .tunnelLost:
            resetCounters()
            state = .blocked(.tunnelLost)
            return [.checkNow]
        case .proxyDown:
            resetCounters()
            proxyIsDown = true
            state = .blocked(.proxyDown)
            return [.checkNow]
        case .proxyRecovered:
            proxyIsDown = false
            goodCount = 0
            return [.checkNow]
        case .settingsChanged:
            return []
        }
    }

    public func snapshot(revision: Int, exemptHosts: [String]) -> GuardSnapshot {
        let reason: BlockReason? = switch state {
        case let .blocked(blockReason): blockReason
        case .checking: settings.strictMode ? .strictAfterNetworkChange : nil
        case .off, .allowed: nil
        }
        return GuardSnapshot(
            revision: revision,
            enabled: Self.isEnabled(settings),
            blocked: trafficBlocked,
            reason: reason,
            mode: settings.mode,
            rules: settings.rulesText.split(whereSeparator: \.isNewline).map(String.init),
            exemptHosts: exemptHosts,
            lastGoodCheckAt: lastGoodCheckAt,
            freshnessSeconds: settings.freshnessSeconds,
            appAbsentPolicy: settings.appAbsentPolicy
        )
    }

    // MARK: - Private

    private mutating func resetCounters() {
        goodCount = 0; badCount = 0
    }

    private mutating func applySettings(_ new: GuardSettings, now: Date) -> [GuardEffect] {
        let wasOff = state == .off
        let old = settings
        settings = new
        if !Self.isEnabled(new) {
            state = .off
            resetCounters()
            return []
        }
        if wasOff {
            return handle(.started, now: now)
        }
        let changed = old.allowedCountries != new.allowedCountries
            || old.blockWhenUnknown != new.blockWhenUnknown
            || old.badChecksToBlock != new.badChecksToBlock
            || old.goodChecksToUnblock != new.goodChecksToUnblock
        return changed ? [.checkNow] : []
    }

    private func seconds(_ value: Int) -> Duration {
        .seconds(max(1, value))
    }

    private func isAllowed(_ country: String) -> Bool {
        let countryCode = country.trimmingCharacters(in: .whitespaces).uppercased()
        return settings.allowedCountries
            .contains { $0.trimmingCharacters(in: .whitespaces).uppercased() == countryCode }
    }

    private mutating func handleCheck(_ country: String?, now: Date) -> [GuardEffect] {
        let badThreshold = max(1, settings.badChecksToBlock)
        let goodThreshold = max(1, settings.goodChecksToUnblock)
        var pendingConfirmation = false

        if let country, isAllowed(country) {
            goodCount += 1
            badCount = 0
            lastGoodCheckAt = now
            switch state {
            case .checking:
                state = .allowed
            case .blocked where goodCount >= goodThreshold && !proxyIsDown:
                state = .allowed
                resetCounters()
            default:
                break
            }
        } else if country != nil || settings.blockWhenUnknown {
            badCount += 1
            goodCount = 0
            let reason: BlockReason = country == nil ? .countryUnknown : .countryNotAllowed
            switch state {
            case let .blocked(current):
                // Instant reasons (tunnel/proxy) are kept; country reasons track the latest result.
                if current == .countryNotAllowed || current == .countryUnknown {
                    state = .blocked(reason)
                }
            default:
                if badCount >= badThreshold {
                    state = .blocked(reason)
                } else {
                    pendingConfirmation = true
                }
            }
        }
        // else: unknown result ignored, counters untouched

        let delay: Int = if pendingConfirmation {
            settings.quickConfirmDelay
        } else if state == .allowed {
            settings.intervalAllowed
        } else {
            settings.intervalBlocked
        }
        return [.scheduleCheck(after: seconds(delay))]
    }
}
