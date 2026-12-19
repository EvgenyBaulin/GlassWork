import Foundation
import IOKit.pwr_mgt
import Observation

/// Live state of the small everyday modules.
@MainActor
@Observable
public final class EverydayStore {
    public private(set) var data: EverydayData
    /// Settable inside the package so tests can draw the states without asking the power manager.
    public internal(set) var isKeepingAwake = false
    /// When Keep Awake stops by itself. Nil keeps it on until it is turned off.
    public private(set) var keepAwakeEnds: Date?
    /// Keeps the Mac running with the screen off. Applies from the next time Keep Awake is turned on.
    @ObservationIgnored public var letsDisplaySleep = false
    /// Applies from the next time Keep Awake is turned on, except for the battery and the triggers, which apply at
    /// once.
    @ObservationIgnored public var keepAwakeRule = KeepAwakeRule() {
        didSet {
            guard keepAwakeRule.triggers != oldValue.triggers else { return }
            onKeepAwakeTriggersChange?(keepAwakeRule.triggers)
            evaluateKeepAwake()
        }
    }

    /// Why Keep Awake is on by itself; nil while it is off or the user turned it on.
    public internal(set) var keepAwakeReason: KeepAwakeReason?
    /// Called when the triggers change, so their watcher starts or stops.
    @ObservationIgnored var onKeepAwakeTriggersChange: ((KeepAwakeTriggers) -> Void)?
    /// When a colour was last copied, so the menu bar item can say "Copied" for a moment.
    public private(set) var lastColourCopy: Date?
    /// Called when a timer reaches zero.
    @ObservationIgnored public var onTimerFinished: ((CountdownTimer) -> Void)?

    @ObservationIgnored private let store: SnapshotStore
    @ObservationIgnored private var assertion: IOPMAssertionID = 0
    /// The user turned Keep Awake on, as opposed to a trigger.
    @ObservationIgnored private var isManualKeepAwake = false
    @ObservationIgnored private var keepAwakeConditions = KeepAwakeConditions()
    @ObservationIgnored private var keepAwakeAutomation = KeepAwakeAutomation()

    public init(store: SnapshotStore = SnapshotStore()) {
        self.store = store
        data = store.read(EverydayData.self, for: EverydayData.key) ?? EverydayData()
    }

    public func update(_ change: (inout EverydayData) -> Void) {
        change(&data)
        try? store.write(data, for: EverydayData.key)
    }

    public func noteColourCopied(at date: Date = Date()) {
        lastColourCopy = date
    }

    public func startTimer(title: String, duration: TimeInterval) {
        update { $0.timers.append(CountdownTimer(title: title, duration: duration, start: Date())) }
    }

    public func dismissFinishedTimer(_ id: UUID) {
        update { $0.finishedTimers.removeAll { $0.id == id } }
    }

    /// Moves finished timers to the finished list and reports them, and ends Keep Awake when its time or the battery
    /// runs out.
    public func tick(at date: Date = Date(), battery: BatterySample? = nil) {
        if isManualKeepAwake, keepAwakeRule.shouldStop(endingAt: keepAwakeEnds, at: date, battery: battery) {
            stopKeepAwake()
        }
        evaluateKeepAwake(battery: battery)
        let finished = data.timers.filter { $0.isFinished(at: date) }
        guard !finished.isEmpty else { return }
        update { data in
            data.timers.removeAll { $0.isFinished(at: date) }
            let done = finished.map { FinishedTimer($0, finishedAt: min($0.endDate ?? date, date)) }
            data.finishedTimers = Array((done.reversed() + data.finishedTimers).prefix(EverydayData.finishedLimit))
        }
        finished.forEach { onTimerFinished?($0) }
    }

    /// Starts a Pomodoro run, or stops the one under way and keeps its finished rounds.
    public func togglePomodoro(at date: Date = Date()) {
        update { data in
            var session = data.pomodoro ?? PomodoroSession()
            if session.isRunning {
                session.stop(at: date)
            } else {
                session.start(at: date)
            }
            data.pomodoro = session
        }
    }

    /// The user's switch. Turning it off while a trigger holds keeps it off until no trigger holds.
    public func toggleKeepAwake(at date: Date = Date()) {
        if isKeepingAwake {
            keepAwakeAutomation.turnedOffByHand(triggers: keepAwakeRule.triggers, conditions: keepAwakeConditions)
            stopKeepAwake()
        } else {
            startManualKeepAwake(minutes: keepAwakeRule.minutes, at: date)
        }
    }

    /// Turns Keep Awake on for this long, or until it is turned off when `minutes` is nil. When it is on already
    /// it is started again, so the deadline and the system's timeout both follow the new choice.
    public func startKeepAwake(minutes: Int?, at date: Date = Date()) {
        stopKeepAwake()
        startManualKeepAwake(minutes: max(minutes ?? 0, 0), at: date)
    }

    /// What the triggers' watcher saw. Keep Awake follows at once.
    public func updateKeepAwakeConditions(_ conditions: KeepAwakeConditions) {
        keepAwakeConditions = conditions
        evaluateKeepAwake()
    }

    /// Extends both the visible deadline and the system assertion's timeout.
    public func extendKeepAwake(by interval: TimeInterval, at date: Date = Date()) {
        guard isKeepingAwake, let end = keepAwakeEnds, interval > 0 else { return }
        let extended = max(end, date).addingTimeInterval(interval)
        let status = IOPMAssertionSetProperty(
            assertion, kIOPMAssertionTimeoutKey as CFString,
            NSNumber(value: extended.timeIntervalSince(date))
        )
        if status == kIOReturnSuccess {
            keepAwakeEnds = extended
        }
    }

    private func startManualKeepAwake(minutes: Int, at date: Date) {
        isManualKeepAwake = startAssertion(minutes: minutes)
        keepAwakeEnds = isManualKeepAwake && minutes > 0 ? date.addingTimeInterval(TimeInterval(minutes) * 60) : nil
        keepAwakeReason = nil
    }

    private func stopKeepAwake() {
        if isKeepingAwake {
            IOPMAssertionRelease(assertion)
        }
        isKeepingAwake = false
        isManualKeepAwake = false
        keepAwakeEnds = nil
        keepAwakeReason = nil
    }

    /// Joins the user's switch with the triggers. A trigger keeps the Mac awake for as long as it holds, so its
    /// assertion has no timeout.
    private func evaluateKeepAwake(battery: BatterySample? = nil) {
        let outcome = keepAwakeAutomation.decide(
            triggers: keepAwakeRule.triggers,
            conditions: keepAwakeConditions,
            isManualOn: isManualKeepAwake,
            isBatteryLow: keepAwakeRule.isBatteryLow(battery ?? keepAwakeConditions.battery)
        )
        if !outcome.isOn {
            if isKeepingAwake {
                stopKeepAwake()
            }
            return
        }
        guard let reason = outcome.reason else { return }
        if !isKeepingAwake {
            _ = startAssertion(minutes: 0)
        }
        keepAwakeReason = isKeepingAwake ? reason : nil
    }

    private func startAssertion(minutes: Int) -> Bool {
        let properties = assertionProperties(minutes: minutes) as CFDictionary
        isKeepingAwake = IOPMAssertionCreateWithProperties(properties, &assertion) == kIOReturnSuccess
        return isKeepingAwake
    }

    /// The system lets go by itself at the end, because no tick runs while the Mac sleeps.
    private func assertionProperties(minutes: Int) -> [String: Any] {
        let type = letsDisplaySleep
            ? kIOPMAssertionTypePreventUserIdleSystemSleep
            : kIOPMAssertionTypePreventUserIdleDisplaySleep
        var properties: [String: Any] = [
            kIOPMAssertionTypeKey: type,
            kIOPMAssertionLevelKey: kIOPMAssertionLevelOn,
            kIOPMAssertionNameKey: "GlassWork Keep Awake",
        ]
        if minutes > 0 {
            properties[kIOPMAssertionTimeoutKey] = minutes * 60
            properties[kIOPMAssertionTimeoutActionKey] = kIOPMAssertionTimeoutActionRelease
        }
        return properties
    }
}
