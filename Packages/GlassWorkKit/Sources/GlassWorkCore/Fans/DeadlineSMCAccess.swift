import Foundation

/// Bounds each synchronous SMC read/write, including startup and Auto readback. The timer never uses
/// the SMC queue. A wedged kernel call cannot be cancelled safely; exiting lets launchd start a clean helper.
public final class DeadlineSMCAccess: FanSMCAccess {
    private let base: FanSMCAccess
    let deadline: SMCOperationDeadline

    public init(
        base: FanSMCAccess,
        timeout: TimeInterval = 5,
        now: @escaping @Sendable () -> TimeInterval = FanClock.now,
        terminate: @escaping @Sendable () -> Void = { _exit(EXIT_FAILURE) }
    ) {
        self.base = base
        deadline = SMCOperationDeadline(timeout: timeout, now: now, terminate: terminate)
    }

    public func read(_ key: String) -> SMCClient.Value? {
        deadline.begin()
        defer { deadline.end() }
        return base.read(key)
    }

    public func write(_ key: String, bytes: [UInt8]) -> Bool {
        deadline.begin()
        defer { deadline.end() }
        return base.write(key, bytes: bytes)
    }
}

final class SMCOperationDeadline: @unchecked Sendable {
    // @unchecked: mutable deadline state is protected by lock; the timer captures self weakly.
    private let lock = NSLock()
    private let timeout: TimeInterval
    private let now: @Sendable () -> TimeInterval
    private let terminate: @Sendable () -> Void
    private var started: TimeInterval?
    private var expired = false
    private let timer: DispatchSourceTimer

    init(
        timeout: TimeInterval,
        now: @escaping @Sendable () -> TimeInterval,
        terminate: @escaping @Sendable () -> Void
    ) {
        self.timeout = timeout
        self.now = now
        self.terminate = terminate
        timer = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "GlassWork.smc.deadline"))
        // Armed only while an operation runs: an idle daemon must not wake up.
        timer.schedule(deadline: .distantFuture)
        timer.setEventHandler { [weak self] in self?.check() }
        timer.resume()
    }

    deinit { timer.cancel() }

    func begin() {
        lock.withLock { started = now() }
        // Repeats in case the first firing lands a moment short of the injected clock's deadline.
        timer.schedule(deadline: .now() + timeout, repeating: 0.1)
    }

    func end() {
        // Also checks completion: a slow call is a failure even if its reply races the timer.
        check()
        lock.withLock { started = nil }
        timer.schedule(deadline: .distantFuture)
    }

    func check() {
        let shouldTerminate = lock.withLock {
            guard !expired, let started, now() - started >= timeout else { return false }
            expired = true
            return true
        }
        if shouldTerminate { terminate() }
    }
}
