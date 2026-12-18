import Foundation
@testable import GlassWorkCore
import Synchronization
import Testing

@MainActor
struct EndpointConnectivityTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let endpoint = Endpoint(url: URL(string: "https://example.com/health")!)

    private func store(probe: @escaping @Sendable (Endpoint) async -> EndpointCheck?) -> ActivityStore {
        ActivityStore(store: SnapshotStore(directory: temporaryFolder()), probe: probe)
    }

    @Test func offlineSkipsDueAndForcedChecksBeforeTheFirstResult() async {
        let calls = Mutex(0)
        let activity = store { _ in
            calls.withLock { $0 += 1 }
            return nil
        }
        activity.setEndpointNetworkAvailable(false)

        await activity.check([endpoint], at: now)
        await activity.check([endpoint], at: now, force: true)

        #expect(calls.withLock { $0 } == 0)
        #expect(activity.endpointsOffline)
        #expect(activity.watchedEndpoints == [endpoint])
        #expect(activity.endpointChecks.isEmpty)
        #expect(activity.endpointHistory.isEmpty)
    }

    @Test func offlinePreservesChecksAndHistory() async {
        let calls = Mutex(0)
        let result = EndpointCheck(date: now, status: 200, milliseconds: 80)
        let activity = store { _ in
            calls.withLock { $0 += 1 }
            return result
        }
        await activity.check([endpoint], at: now)
        let checks = activity.endpointChecks
        let history = activity.endpointHistory

        activity.setEndpointNetworkAvailable(false)
        #expect(activity.endpointsOffline)
        await activity.check([endpoint], at: now.addingTimeInterval(7200))
        await activity.check([endpoint], at: now.addingTimeInterval(7200), force: true)

        #expect(calls.withLock { $0 } == 1)
        #expect(activity.endpointChecks == checks)
        #expect(activity.endpointHistory == history)
    }

    @Test func reconnectChecksEveryEndpointBeforeItsIntervalExpires() async throws {
        let calls = Mutex(0)
        let result = EndpointCheck(date: now, status: 200, milliseconds: 80)
        let activity = store { _ in
            calls.withLock { $0 += 1 }
            return result
        }
        let second = try Endpoint(url: #require(URL(string: "https://example.com/other")))
        let endpoints = [endpoint, second].map { endpoint in
            var endpoint = endpoint
            endpoint.interval = 3600
            return endpoint
        }
        await activity.check(endpoints, at: now)
        activity.setEndpointNetworkAvailable(false)
        activity.setEndpointNetworkAvailable(true)

        await activity.check(endpoints, at: now.addingTimeInterval(1))
        activity.setEndpointNetworkAvailable(true)
        await activity.check(endpoints, at: now.addingTimeInterval(2))

        #expect(calls.withLock { $0 } == 4)
        #expect(!activity.endpointsOffline)
        #expect(activity.endpointChecks[endpoint.id]?.count == 2)
        #expect(activity.endpointChecks[second.id]?.count == 2)
    }

    @Test func aPathChangeDuringAProbeDiscardsItsAnswerAndStopsTheRound() async throws {
        let probe = SuspendedEndpointProbe()
        let activity = store { _ in await probe.check() }
        let second = try Endpoint(url: #require(URL(string: "https://example.com/other")))
        let task = Task { await activity.check([endpoint, second], at: now) }
        await probe.waitUntilStarted()

        activity.setEndpointNetworkAvailable(false)
        probe.finish(EndpointCheck(date: now, status: nil, milliseconds: nil))
        await task.value

        #expect(activity.endpointsOffline)
        #expect(activity.endpointChecks.isEmpty)
        #expect(activity.endpointHistory.isEmpty)
        #expect(probe.calls == 1)
    }
}

@MainActor
private final class SuspendedEndpointProbe {
    private var pending: CheckedContinuation<EndpointCheck?, Never>?
    private var started: CheckedContinuation<Void, Never>?
    private(set) var calls = 0

    func check() async -> EndpointCheck? {
        calls += 1
        return await withCheckedContinuation { continuation in
            pending = continuation
            started?.resume()
            started = nil
        }
    }

    func waitUntilStarted() async {
        guard pending == nil else { return }
        await withCheckedContinuation { started = $0 }
    }

    func finish(_ result: EndpointCheck) {
        pending?.resume(returning: result)
        pending = nil
    }
}
