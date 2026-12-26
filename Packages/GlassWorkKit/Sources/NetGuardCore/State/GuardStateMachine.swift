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

    /// Some rule lines cannot be used; carried in the snapshot so the UI can say so next to the state.
    public private(set) var rulesHaveProblems: Bool

    private var goodCount = 0
    private var proxyIsDown = false
    /// Protection was just started or turned on: traffic stays paused until the first good check, in
    /// any mode, so a pause from before is never lifted without a check.
    private var awaitingFirstGood = false

    public init(settings: GuardSettings) {
        self.settings = settings
        rulesHaveProblems = Self.rulesHaveProblems(settings.rulesText)
        // Enabled settings still begin in `.off`; `.started` moves to `.checking`.
        state = .off
    }

    /// An unreadable settings file keeps protection on: it is not known what the user allowed.
    public static func isEnabled(_ settings: GuardSettings) -> Bool {
        settings.unreadable || (isConfigured(settings) && settings.pausedUntil == nil)
    }

    private static func isConfigured(_ settings: GuardSettings) -> Bool {
        settings.protectionEnabled && !settings.allowedCountries.isEmpty
    }

    private static func rulesHaveProblems(_ text: String) -> Bool {
        !RuleSet.parse(text).issues.isEmpty
    }

    public var trafficBlocked: Bool {
        switch state {
        case .off, .allowed: false
        case .checking: settings.strictMode || awaitingFirstGood
        case .blocked: true
        }
    }

    public mutating func handle(_ event: GuardEvent, now: Date) -> [GuardEffect] {
        let effects = process(event, now: now)
        if settings.unreadable, state != .off {
            state = .blocked(.settingsUnreadable)
        }
        return effects
    }

    private mutating func process(_ event: GuardEvent, now: Date) -> [GuardEffect] {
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
            if case .started = event {
                awaitingFirstGood = true
            }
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
        case .checking where settings.strictMode: .strictAfterNetworkChange
        case .checking: awaitingFirstGood ? .countryUnknown : nil
        case .off, .allowed: nil
        }
        // Unreadable settings: the rules are unknown, so everything that is not exempt is paused.
        let unreadable = settings.unreadable
        // A temporary pause is sent as blocking with an end time: the filter lifts the block until then and
        // applies it again by itself, whether or not the app is still there.
        let pausedUntil = !unreadable && Self.isConfigured(settings) ? settings.pausedUntil : nil
        return GuardSnapshot(
            revision: revision,
            enabled: Self.isEnabled(settings) || pausedUntil != nil,
            blocked: trafficBlocked || pausedUntil != nil,
            reason: pausedUntil == nil ? reason : .countryUnknown,
            mode: unreadable ? .allowOnlyListed : settings.mode,
            rules: unreadable ? [] : settings.rulesText.split(whereSeparator: \.isNewline).map(String.init),
            exemptHosts: exemptHosts,
            lastGoodCheckAt: lastGoodCheckAt,
            freshnessSeconds: settings.freshnessSeconds,
            appAbsentPolicy: unreadable ? .block : settings.appAbsentPolicy,
            rulesHaveProblems: rulesHaveProblems,
            pausedUntil: pausedUntil
        )
    }

    // MARK: - Private

    private mutating func resetCounters() {
        goodCount = 0
    }

    private mutating func applySettings(_ new: GuardSettings, now: Date) -> [GuardEffect] {
        let wasOff = state == .off
        let old = settings
        settings = new
        if old.rulesText != new.rulesText {
            rulesHaveProblems = Self.rulesHaveProblems(new.rulesText)
        }
        if !Self.isEnabled(new) {
            state = .off
            resetCounters()
            return []
        }
        if wasOff {
            return handle(.started, now: now)
        }
        if old.unreadable, !new.unreadable {
            // The file was replaced: start over, still paused until a good check.
            state = .off
            return handle(.started, now: now)
        }
        let changed = old.allowedCountries != new.allowedCountries
            || old.blockWhenUnknown != new.blockWhenUnknown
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
        if settings.unreadable {
            return [.scheduleCheck(after: seconds(settings.intervalBlocked))]
        }
        let goodThreshold = max(1, settings.goodChecksToUnblock)
        var pendingConfirmation = false

        if let country, isAllowed(country) {
            goodCount += 1
            lastGoodCheckAt = now
            switch state {
            case .checking:
                state = .allowed
                awaitingFirstGood = false
            case .blocked where goodCount >= goodThreshold && !proxyIsDown:
                state = .allowed
                awaitingFirstGood = false
                resetCounters()
            case .blocked where !proxyIsDown:
                // Lifting a pause needs confirmation: the next check comes soon.
                pendingConfirmation = true
            default:
                break
            }
        } else if country != nil || settings.blockWhenUnknown {
            goodCount = 0
            let reason: BlockReason = country == nil ? .countryUnknown : .countryNotAllowed
            switch state {
            case let .blocked(current):
                // Instant reasons (tunnel/proxy) are kept; country reasons track the latest result.
                if current == .countryNotAllowed || current == .countryUnknown {
                    state = .blocked(reason)
                }
            default:
                // The first bad or unknown result pauses at once; only lifting the pause is confirmed.
                state = .blocked(reason)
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
