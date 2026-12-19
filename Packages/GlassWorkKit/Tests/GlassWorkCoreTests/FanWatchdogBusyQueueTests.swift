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
}
