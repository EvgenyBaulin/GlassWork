import Foundation
@testable import GlassWorkCore
import Testing

/// The failsafe must not wait for a fan takeover that macOS keeps refusing.
struct FanWatchdogBusyQueueTests {
    private final class Gate: @unchecked Sendable {
        // @unchecked: a semaphore and a lock-guarded counter.
        private let semaphore = DispatchSemaphore(value: 0)
        private let lock = NSLock()
        private var count = 0
        private var open = false

        var entered: Int { lock.withLock { count } }

        func pause() {
            lock.withLock { count += 1 }
            if !lock.withLock({ open }) { semaphore.wait() }
        }

        func release() {
            lock.withLock { open = true }
            for _ in 0 ..< 2000 { semaphore.signal() }
        }
    }

    private final class Clock: @unchecked Sendable {
        // @unchecked: guarded by its lock.
        private let lock = NSLock()
        private var value: TimeInterval = 0

        var time: TimeInterval {
            get { lock.withLock { value } }
            set { lock.withLock { value = newValue } }
        }
    }

    @Test func theWatchdogFiresWhileATakeoverIsStillWaiting() async {
        let smc = FakeSMC()
        smc.refusals["F1Md"] = 100_000
        let gate = Gate()
        let clock = Clock()
        let queue = DispatchQueue(label: "test.busy")
        let server = FanHelperServer(
            service: FanHelperService(smc: smc, pause: { _ in gate.pause() }),
            queue: queue,
            requirement: nil,
            acceptsUnsigned: true,
            now: { clock.time }
        )
        let listener = NSXPCListener.anonymous()
        listener.delegate = server
        listener.resume()
        let client = FanHelperConnection(connection: NSXPCConnection(listenerEndpoint: listener.endpoint), onLost: {})

        #expect(await client.send(FanCommand(fan: 0, action: .max)))
        #expect(smc.number("F0Md") == 1)

        // Fan 1 stays in "waiting for macOS" and holds the work queue.
        let stuck = Task { await client.send(FanCommand(fan: 1, action: .max)) }
        for _ in 0 ..< 500 where gate.entered == 0 {
            try? await Task.sleep(for: .milliseconds(10))
        }
        #expect(gate.entered > 0)

        clock.time = FanWatchdog.timeout + 1
        server.watchdogTick() // returns although the queue is blocked
        gate.release()
        #expect(await stuck.value == false)
        queue.sync {}
        queue.sync {}

        #expect(smc.number("F0Md") == 3)
        // The takeover stopped instead of running its 120 attempts.
        #expect(100_000 - (smc.refusals["F1Md"] ?? 0) < 10)
        client.disconnect()
    }

    private final class BlockedSMC: FanSMCAccess {
        let base = FakeSMC()
        let gate: Gate
        init(gate: Gate) { self.gate = gate }
        func read(_ key: String) -> SMCClient.Value? { base.read(key) }
        func write(_ key: String, bytes: [UInt8]) -> Bool {
            gate.pause()
            return base.write(key, bytes: bytes)
        }
    }

    @Test func aBlockedSMCCallExpiresWithoutWaitingForItsQueue() async {
        let gate = Gate()
        defer { gate.release() }
        let clock = Clock()
        let exits = Clock()
        let smc = DeadlineSMCAccess(
            base: BlockedSMC(gate: gate),
            now: { clock.time },
            terminate: { exits.time += 1 }
        )
        let server = FanHelperServer(
            service: FanHelperService(smc: smc),
            queue: DispatchQueue(label: "test.deadline"),
            requirement: nil,
            acceptsUnsigned: true,
            now: { clock.time }
        )
        let listener = NSXPCListener.anonymous()
        listener.delegate = server
        listener.resume()
        let client = FanHelperConnection(connection: NSXPCConnection(listenerEndpoint: listener.endpoint), onLost: {})
        let command = Task { await client.send(FanCommand(fan: 0, action: .max)) }
        for _ in 0 ..< 500 where gate.entered == 0 {
            try? await Task.sleep(for: .milliseconds(10))
        }
        #expect(gate.entered > 0)
        clock.time = 4.9
        smc.deadline.check()
        #expect(exits.time == 0)
        clock.time = 5
        smc.deadline.check()
        #expect(exits.time == 1)
        smc.deadline.check()
        #expect(exits.time == 1)
        gate.release()
        _ = await command.value
        client.disconnect()
    }

    /// The real timer and clock: nobody calls `check()`, and the calling thread is stuck inside the SMC.
    @Test func theDeadlineTimerFiresWhileTheCallingThreadIsBlocked() {
        let stuck = StuckSMC()
        let release = stuck.release
        let smc = DeadlineSMCAccess(base: stuck, timeout: 0.05, terminate: { release.signal() })
        _ = smc.write("F0Md", bytes: [0])
        #expect(stuck.wasReleased)
    }

    private final class StuckSMC: FanSMCAccess {
        let release = DispatchSemaphore(value: 0)
        private(set) var wasReleased = false
        func read(_: String) -> SMCClient.Value? { nil }
        func write(_: String, bytes _: [UInt8]) -> Bool {
            wasReleased = release.wait(timeout: .now() + 30) == .success
            return true
        }
    }

    @Test func anUnansweredXPCRequestReturnsFailure() async {
        let gate = Gate()
        defer { gate.release() }
        let smc = BlockedSMC(gate: gate)
        let queue = DispatchQueue(label: "test.reply-timeout")
        let server = FanHelperServer(
            service: FanHelperService(smc: smc),
            queue: queue,
            requirement: nil,
            acceptsUnsigned: true,
            now: { 0 }
        )
        let listener = NSXPCListener.anonymous()
        listener.delegate = server
        listener.resume()
        let client = FanHelperConnection(
            connection: NSXPCConnection(listenerEndpoint: listener.endpoint),
            replyTimeout: 0.05,
            onLost: {}
        )
        #expect(await client.send(FanCommand(fan: 0, action: .max)) == false)
        gate.release()
        queue.sync {}
        client.disconnect()
    }

    @Test func sleepRestoresEveryFanWithoutChargingAndConfirmsTheWrites() {
        let smc = FakeSMC(mode: 1)
        let server = FanHelperServer(
            service: FanHelperService(smc: smc, pause: { _ in }),
            queue: DispatchQueue(label: "test.sleep"),
            requirement: nil,
            now: { 0 }
        )
        #expect(server.systemWillSleep())
        #expect(smc.number("F0Md") == 3)
        #expect(smc.number("F1Md") == 3)
        smc.set("F1Md", .init(type: "ui8 ", bytes: [1]))
        smc.ignored.insert("F1Md")
        #expect(!server.systemWillSleep())
    }

    @Test func sleepRejectsQueuedManualCommandsUntilWake() async {
        let smc = FakeSMC(mode: 1)
        let server = FanHelperServer(
            service: FanHelperService(smc: smc, pause: { _ in }),
            queue: DispatchQueue(label: "test.sleep.commands"),
            requirement: nil,
            acceptsUnsigned: true,
            now: { 0 }
        )
        let listener = NSXPCListener.anonymous()
        listener.delegate = server
        listener.resume()
        let client = FanHelperConnection(connection: NSXPCConnection(listenerEndpoint: listener.endpoint), onLost: {})
        #expect(server.systemWillSleep())
        #expect(await client.send(FanCommand(fan: 0, action: .max)) == false)
        #expect(smc.number("F0Md") == 3)
        server.systemDidWake()
        #expect(await client.send(FanCommand(fan: 0, action: .max)))
        client.disconnect()
    }

    @Test func startupRestoresFansLeftInManual() {
        let smc = FakeSMC(mode: 1)
        let queue = DispatchQueue(label: "test.startup")
        let server = FanHelperServer(
            service: FanHelperService(smc: smc, pause: { _ in }),
            queue: queue,
            requirement: nil,
            now: { 0 }
        )
        server.start()
        queue.sync {}
        #expect(smc.number("F0Md") == 3)
        #expect(smc.number("F1Md") == 3)
    }
}
