import Foundation
import Security

/// Names shared by the app, the helper and the launchd property list.
public enum FanHelperIdentity {
    public static let appIdentifier = "io.github.evgenybaulin.GlassWork"
    public static let helperIdentifier = "io.github.evgenybaulin.GlassWork.FanHelper"
    public static let machService = helperIdentifier
    public static let plistName = "\(helperIdentifier).plist"

    /// Code requirement for a peer signed by the same team, or nil when there is no team to compare.
    /// Without one the caller refuses the connection: an unsigned build must never reach the fans.
    public static func requirement(identifier: String, team: String?) -> String? {
        guard let team, !team.isEmpty, team.allSatisfy({ $0.isLetter || $0.isNumber }) else { return nil }
        return "identifier \"\(identifier)\" and anchor apple generic "
            + "and certificate leaf[subject.OU] = \"\(team)\""
    }

    /// The team that signed the running process. Read from the signature, so it cannot be faked by a file.
    public static func currentTeam() -> String? {
        var code: SecCode?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code else { return nil }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode else { return nil }
        var information: CFDictionary?
        let flags = SecCSFlags(rawValue: kSecCSSigningInformation)
        guard SecCodeCopySigningInformation(staticCode, flags, &information) == errSecSuccess else { return nil }
        return (information as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] as? String
    }
}

/// The whole XPC surface of the helper: fan commands, charging switches, and proof that the app is alive.
@objc public protocol FanHelperXPC {
    /// `action` is a `FanCommand.WireAction`; `rpm` matters only for a target.
    func setFan(_ fan: Int, action: Int, rpm: Double, reply: @escaping @Sendable (Bool) -> Void)
    /// Two yes-or-no answers, never bytes: the helper picks the SMC values itself. Sent again on every
    /// tick while charging is held, so it also tells the helper that the app is alive.
    func setCharging(_ allowsCharging: Bool, adapterOn: Bool, reply: @escaping @Sendable (Bool) -> Void)
    /// Replies true while the helper still holds a fan, false once it has given them back.
    func heartbeat(reply: @escaping @Sendable (Bool) -> Void)
}

public extension FanCommand {
    enum WireAction: Int, Sendable {
        case auto, max, target
    }

    /// Nil for anything that is not a well-formed command.
    init?(fan: Int, wireAction: Int, rpm: Double) {
        switch WireAction(rawValue: wireAction) {
        case .auto: self.init(fan: fan, action: .auto)
        case .max: self.init(fan: fan, action: .max)
        case .target:
            guard rpm.isFinite else { return nil }
            self.init(fan: fan, action: .target(rpm))
        case nil: return nil
        }
    }

    var wire: (action: WireAction, rpm: Double) {
        switch action {
        case .auto: (.auto, 0)
        case .max: (.max, 0)
        case let .target(rpm): (.target, rpm)
        }
    }
}

/// The daemon's XPC server: accepts signed clients, runs commands and watches over them.
public final class FanHelperServer: NSObject, NSXPCListenerDelegate, @unchecked Sendable {
    // @unchecked: everything mutable is touched only on `queue`, except the fan watchdog state under `stateLock`
    // and `connectionCount` under its lock. The watchdog never waits for `queue`: SMC work can keep it busy for
    // half a minute.
    private let service: FanHelperService
    private let charging: ChargeHelperService?
    private let queue: DispatchQueue
    private let requirement: String?
    private let acceptsUnsigned: Bool
    private let now: @Sendable () -> TimeInterval
    private let watchdogQueue: DispatchQueue
    private let stateLock = NSLock()
    private var watchdogState: FanWatchdog
    private var armed = false
    private var sleeping = false
    /// The watchdog has found the app silent and fans must go back, whatever commands are still waiting.
    private var expiryPending = false
    private var tickQueued = false
    private var timer: DispatchSourceTimer?
    /// True from the first command that holds charging until charging is back to normal.
    private var chargingArmed = false
    /// What charging was last set to. Assumed the worst after a failed request.
    private var chargeOutput = ChargeOutput.normal
    /// The connection that holds charging. Its departure alone restores charging, whatever the fans do.
    private var chargeOwner: Int?
    /// Charging has its own silence timer: fan heartbeats must not keep a held battery held.
    private var lastChargeContact: TimeInterval
    /// Guarded by `countLock`, not `queue`: the listener asks for a number on its own thread.
    private var connectionCount = 0
    private let countLock = NSLock()

    /// True from the first command that takes a fan until the fans are back with the system.
    private var fansArmed: Bool {
        get { stateLock.withLock { armed } }
        set { stateLock.withLock { armed = newValue } }
    }

    private func withWatchdog<T>(_ body: (inout FanWatchdog) -> T) -> T {
        stateLock.withLock { body(&watchdogState) }
    }

    private var isArmed: Bool {
        fansArmed || chargingArmed
    }

    /// With `requirement` nil every connection is refused, unless `acceptsUnsigned` is set for a test.
    public init(
        service: FanHelperService,
        charging: ChargeHelperService? = nil,
        queue: DispatchQueue,
        requirement: String?,
        acceptsUnsigned: Bool = false,
        now: @escaping @Sendable () -> TimeInterval
    ) {
        self.service = service
        self.charging = charging
        self.queue = queue
        self.requirement = requirement
        self.acceptsUnsigned = acceptsUnsigned
        self.now = now
        watchdogState = FanWatchdog(now: now())
        watchdogQueue = DispatchQueue(label: "\(queue.label).watchdog")
        lastChargeContact = now()
    }

    /// A crash may have left a fan in manual mode or charging paused, so every launch starts by undoing it.
    /// Charging is touched only when this helper left it held, so another battery tool's choice survives.
    public func start() {
        queue.async { [self] in
            chargingArmed = charging?.wasLeftHeld ?? false
            restore()
            if chargingArmed {
                // Still held after a failed restore: watched from now on like any other hold.
                chargeOutput = ChargeOutput(allowsCharging: false, adapterOn: false)
            }
            // Its own queue: this one can be busy for half a minute waiting for macOS to release the fans.
            let source = DispatchSource.makeTimerSource(queue: watchdogQueue)
            source.schedule(deadline: .now() + 1, repeating: 1)
            source.setEventHandler { [weak self] in self?.watchdogTick() }
            source.resume()
            timer = source
        }
    }

    /// For the signal handler that ends the daemon. Blocks until the fans are handed back.
    /// Returns false when they could not be.
    public func shutdown() -> Bool {
        queue.sync {
            restore()
            return !isArmed
        }
    }

    public func listener(_: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        if let requirement {
            connection.setCodeSigningRequirement(requirement)
        } else if !acceptsUnsigned {
            return false
        }
        connection.exportedInterface = NSXPCInterface(with: FanHelperXPC.self)
        let number = countLock.withLock {
            connectionCount += 1
            return connectionCount
        }
        connection.exportedObject = Exported(server: self, connection: number)
        // Both handlers can fire for one connection, and only one of them may count as a departure.
        let departure = Departure { [weak self] in self?.clientLeft(number) }
        connection.invalidationHandler = { departure.fire() }
        connection.interruptionHandler = { departure.fire() }
        withWatchdog { $0.clientConnected() }
        connection.resume()
        return true
    }

    fileprivate func handle(_ command: FanCommand?, reply: @escaping @Sendable (Bool) -> Void) {
        // A message proves the app is alive even while earlier work still holds the queue.
        withWatchdog { $0.contact(at: now()) }
        queue.async { [self] in
            if stateLock.withLock({ sleeping }), command?.action != .auto {
                reply(false)
                return
            }
            let succeeded = command.map { service.execute($0) } ?? false
            // Stamped again after the work: taking control can block for seconds.
            withWatchdog { $0.contact(at: now()) }
            // Trusts the command as well as the readback: a watchdog disarmed by mistake is the worse error.
            let tookFan = succeeded && command?.action != .auto
            fansArmed = tookFan || !succeeded || service.hasManualFans
            reply(succeeded)
        }
    }

    fileprivate func handle(
        _ output: ChargeOutput,
        from connection: Int,
        reply: @escaping @Sendable (Bool) -> Void
    ) {
        queue.async { [self] in
            let succeeded = charging?.apply(output) ?? false
            lastChargeContact = now()
            // A failed request may have moved either switch, so it is watched like the worst hold.
            chargingArmed = !output.isNormal || !succeeded
            chargeOutput = succeeded ? output : ChargeOutput(allowsCharging: false, adapterOn: false)
            chargeOwner = chargingArmed ? connection : nil
            reply(succeeded)
        }
    }

    /// The fan client's proof of life. Replies true while the helper still holds a fan.
    fileprivate func heartbeat(reply: @escaping @Sendable (Bool) -> Void) {
        // Answered at once: it must not wait behind a fan takeover that is still retrying.
        withWatchdog { $0.contact(at: now()) }
        reply(fansArmed)
    }

    /// For the helper's own sleep notice: fans go back to the system, and a Mac must never sleep running from its
    /// battery while plugged in. A paused charge may stay; its long silence limit ends it during a long sleep.
    /// Returns false when a fan could not be confirmed in Auto.
    @discardableResult
    public func systemWillSleep() -> Bool {
        stateLock.withLock { sleeping = true }
        requestFanRestore()
        return queue.sync {
            stateLock.withLock { expiryPending = false }
            fansArmed = !service.restoreAuto()
            // The adapter is reconnected even when a fan would not go back.
            if chargingArmed, !chargeOutput.adapterOn, let charging, charging.reconnectAdapter() {
                chargeOutput.adapterOn = true
            }
            return !fansArmed
        }
    }

    public func systemDidWake() {
        stateLock.withLock { sleeping = false }
    }

    private func clientLeft(_ connection: Int) {
        let wasLast = withWatchdog { $0.clientLeft() }
        if wasLast {
            requestFanRestore()
        }
        queue.async { [self] in
            if wasLast {
                restore()
            } else if chargingArmed, chargeOwner == connection {
                restoreCharging()
            }
        }
    }

    /// Any thread: makes a takeover in progress stop at its next step so the restore queued behind it starts soon.
    private func requestFanRestore() {
        stateLock.withLock { expiryPending = true }
        service.interrupt()
    }

    /// The timer's step, on the watchdog's own queue. Only looks at state under `stateLock`, then leaves the
    /// work to `queue`.
    func watchdogTick() {
        let expired = stateLock.withLock { armed && watchdogState.hasExpired(at: now()) }
        if expired {
            requestFanRestore()
        }
        let alreadyQueued = stateLock.withLock {
            defer { tickQueued = true }
            return tickQueued
        }
        guard !alreadyQueued else { return }
        queue.async { [self] in
            stateLock.withLock { tickQueued = false }
            checkWatchdog()
        }
    }

    /// Runs on `queue`. A restore that fails stays armed, so it is tried again on the next tick.
    func checkWatchdog() {
        let expired = stateLock.withLock {
            defer { expiryPending = false }
            return expiryPending || (armed && watchdogState.hasExpired(at: now()))
        }
        if expired {
            fansArmed = !service.restoreAuto()
        }
        if chargingArmed, now() - lastChargeContact > ChargeHelperService.silenceLimit(for: chargeOutput) {
            restoreCharging()
        }
    }

    private func restore() {
        stateLock.withLock { expiryPending = false }
        fansArmed = !service.restoreAuto()
        if chargingArmed {
            restoreCharging()
        }
    }

    private func restoreCharging() {
        guard let charging else {
            chargingArmed = false
            return
        }
        chargingArmed = !charging.restoreNormal()
        if !chargingArmed {
            chargeOutput = .normal
            chargeOwner = nil
        }
    }
}

private final class Departure: @unchecked Sendable {
    // @unchecked: `fired` is guarded by `lock`, the action is immutable.
    private let lock = NSLock()
    private var fired = false
    private let action: @Sendable () -> Void

    init(action: @escaping @Sendable () -> Void) {
        self.action = action
    }

    func fire() {
        let isFirst = lock.withLock {
            defer { fired = true }
            return !fired
        }
        if isFirst {
            action()
        }
    }
}

private final class Exported: NSObject, FanHelperXPC, @unchecked Sendable {
    // @unchecked: holds immutable values and a server that does its own serialising.
    private let server: FanHelperServer
    private let connection: Int

    init(server: FanHelperServer, connection: Int) {
        self.server = server
        self.connection = connection
    }

    func setFan(_ fan: Int, action: Int, rpm: Double, reply: @escaping @Sendable (Bool) -> Void) {
        server.handle(FanCommand(fan: fan, wireAction: action, rpm: rpm), reply: reply)
    }

    func setCharging(_ allowsCharging: Bool, adapterOn: Bool, reply: @escaping @Sendable (Bool) -> Void) {
        server.handle(
            ChargeOutput(allowsCharging: allowsCharging, adapterOn: adapterOn),
            from: connection,
            reply: reply
        )
    }

    func heartbeat(reply: @escaping @Sendable (Bool) -> Void) {
        server.heartbeat(reply: reply)
    }
}
