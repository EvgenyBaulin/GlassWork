import Foundation
@testable import NetGuardCore
import Testing

// @unchecked: the tests drive the engine from one thread; the hook only runs inside those calls.
/// Runs an action while the engine resolves a flow's source, which happens outside its lock: the place
/// where another callback can interleave.
private final class SourceHook: @unchecked Sendable {
    var action: (() -> Void)?

    func fire() {
        let action = action
        self.action = nil
        action?()
    }
}

private final class Harness {
    typealias Engine = FilterEngine<Int>

    let start = Date(timeIntervalSince1970: 1_000_000)
    let engine: Engine
    let hook = SourceHook()
    private var revision = 0
    private var ids: [Int: UUID] = [:]

    init(limits: Engine.Limits = Engine.Limits()) {
        let hook = hook
        engine = Engine(core: FilterCore(stored: nil, configured: false), limits: limits) { _ in
            hook.fire()
            return .other
        }
    }

    func at(_ seconds: TimeInterval) -> Date {
        start.addingTimeInterval(seconds)
    }

    func id(_ handle: Int) -> UUID {
        if let id = ids[handle] {
            return id
        }
        let id = UUID()
        ids[handle] = id
        return id
    }

    @discardableResult
    func send(
        _ mode: BlockMode,
        blocked: Bool = false,
        rules: [String] = ["domain:listed.test"],
        at seconds: TimeInterval
    )
        -> Engine.Effects
    {
        revision += 1
        let snapshot = GuardSnapshot(
            revision: revision, enabled: true, blocked: blocked, reason: nil, mode: mode, rules: rules,
            exemptHosts: [], lastGoodCheckAt: start, freshnessSeconds: nil, appAbsentPolicy: .block
        )
        let data = (try? JSONEncoder().encode(snapshot)) ?? Data()
        return engine.apply(FilterCore.prepare(data), data: data, connection: 1, now: at(seconds)).effects
    }

    static func named(_ host: String) -> FlowInfo {
        FlowInfo(host: host, remoteIP: "203.0.113.5", remotePort: 443)
    }

    static let unnamed = FlowInfo(host: nil, remoteIP: "203.0.113.9", remotePort: 80, nameFinal: false)

    func open(_ handle: Int, _ info: FlowInfo, at seconds: TimeInterval) -> FlowDecision {
        engine.newFlow(handle, id: id(handle), info: info, token: nil, now: at(seconds)).action
    }

    func data(
        _ handle: Int,
        _ bytes: Data,
        outbound: Bool = true,
        offset: Int = 0,
        info: FlowInfo = Harness.unnamed,
        at seconds: TimeInterval
    ) -> Engine.DataAction {
        let chunk = Engine.Chunk(handle: handle, id: id(handle), outbound: outbound, offset: offset, bytes: bytes)
        return engine.data(chunk, now: at(seconds)) { (info, nil) }.action
    }

    static func request(_ host: String) -> Data {
        Data("GET / HTTP/1.1\r\nHost: \(host)\r\n\r\n".utf8)
    }

    static let partialRequest = Data("GET / HTTP/1.1\r\nHo".utf8)
}

struct FilterEngineTests {
    /// The app went silent (strict pause), came back through heartbeats only, then went silent again:
    /// the second pause must drop the flows opened in between too.
    @Test func strictPauseIsRefreshedWhenTheAppComesBackSilently() {
        let harness = Harness()
        harness.send(.allowOnlyListed, at: 0)
        #expect(harness.open(1, Harness.named("listed.test"), at: 0) == .inspect)
        #expect(harness.engine.tick(now: harness.at(7)).drops == [1])
        harness.engine.heartbeat(connection: 1, now: harness.at(8))
        _ = harness.engine.tick(now: harness.at(8))
        #expect(harness.open(2, Harness.named("listed.test"), at: 8) == .inspect)
        #expect(harness.engine.tick(now: harness.at(15)).drops == [2])
    }

    /// A flow the table forgot (its name came from the system, so it can be rebuilt) is an existing flow:
    /// during a strict pause it is dropped like the ones the sweep saw.
    @Test func forgottenFlowRebuiltDuringAStrictPauseIsDropped() {
        var limits = FilterEngine<Int>.Limits()
        limits.flowCacheLimit = 2
        let harness = Harness(limits: limits)
        harness.send(.allowOnlyListed, at: 0)
        for handle in 1 ... 3 {
            #expect(harness.open(handle, Harness.named("listed.test"), at: 0) == .inspect)
        }
        #expect(Set(harness.engine.tick(now: harness.at(7)).drops) == [2, 3])
        let action = harness.data(1, Data("x".utf8), offset: 10, info: Harness.named("listed.test"), at: 7.5)
        #expect(action == .drop)
    }

    /// The table forgets a flow whose name came from its bytes while a callback of that flow is being
    /// inspected outside the lock: the callback must not rebuild it as an unnamed flow.
    @Test func flowForgottenDuringItsInspectionIsDropped() {
        var limits = FilterEngine<Int>.Limits()
        limits.flowCacheLimit = 2
        let harness = Harness(limits: limits)
        harness.send(.blockListed, rules: ["domain:listed.test", "domain:other.test"], at: 0)
        #expect(harness.open(1, Harness.unnamed, at: 0) == .inspect)
        #expect(harness.data(1, Harness.partialRequest, at: 0) == .wait(Harness.partialRequest.count + 1))
        harness.hook.action = {
            _ = harness.open(2, Harness.named("a.test"), at: 0)
            _ = harness.open(3, Harness.named("b.test"), at: 0)
        }
        #expect(harness.data(1, Harness.request("other.test"), at: 0) == .drop)
    }

    /// While a flow is paused, data shown in the other direction must not rebuild it without its name.
    @Test func dataOfAPausedFlowIsDropped() {
        let harness = Harness()
        harness.send(.blockListed, at: 0)
        let wired = PathSignature(satisfied: true, interfaces: ["en0"], gateways: ["g"], ipv4: true, ipv6: false)
        _ = harness.engine.pathUpdate(wired, now: harness.at(0))
        #expect(harness.open(1, Harness.unnamed, at: 0) == .inspect)
        let request = Harness.request("listed.test")
        #expect(harness.data(1, request, at: 0) == .pass(request.count))
        var wifi = wired
        wifi.interfaces = ["en1"]
        _ = harness.engine.pathUpdate(wifi, now: harness.at(1))
        #expect(harness.data(1, request, offset: request.count, at: 1) == .pause)
        #expect(harness.data(1, Data("reply".utf8), outbound: false, info: Harness.unnamed, at: 1.1) == .drop)
        #expect(harness.engine.tick(now: harness.at(2)).resumes.isEmpty)
    }

    /// The outbound side ends before the name is known: the held bytes are passed (or the flow is
    /// dropped), but its inbound side stays inspected rather than getting a final allow.
    @Test func outboundEndBeforeTheNameKeepsInboundInspected() {
        let harness = Harness()
        harness.send(.blockListed, at: 0)
        #expect(harness.open(1, Harness.unnamed, at: 0) == .inspect)
        _ = harness.data(1, Harness.partialRequest, at: 0)
        let ended = harness.engine.complete(id: harness.id(1), outbound: true, now: harness.at(0))
        #expect(ended == .release(Harness.partialRequest.count))
        #expect(harness.data(1, Data("reply".utf8), outbound: false, at: 0.5) == .pass(5))
        let effects = harness.send(.allowOnlyListed, blocked: true, at: 1)
        #expect(effects.drops == [1])
    }

    /// A client that sends part of a request and waits is not held forever: at the deadline its name
    /// is settled from what it sent, and the policy passes or drops it.
    @Test func flowWaitingForItsNameIsSettledAtTheDeadline() {
        let harness = Harness()
        harness.send(.allowOnlyListed, at: 0)
        #expect(harness.open(1, Harness.unnamed, at: 0) == .inspect)
        _ = harness.data(1, Harness.partialRequest, at: 0)
        #expect(harness.engine.tick(now: harness.at(1)).releases.isEmpty)
        let released = harness.engine.tick(now: harness.at(2.5)).releases
        #expect(released.map(\.handle) == [1])
        #expect(released.map(\.bytes) == [Harness.partialRequest.count])
    }

    @Test func nameDeadlineFailsClosedForAffectedFlows() {
        let harness = Harness()
        harness.send(.allowOnlyListed, at: 0)
        let wired = PathSignature(satisfied: true, interfaces: ["en0"], gateways: ["g"], ipv4: true, ipv6: false)
        _ = harness.engine.pathUpdate(wired, now: harness.at(0))
        #expect(harness.open(1, Harness.unnamed, at: 0) == .inspect)
        _ = harness.data(1, Harness.partialRequest, at: 0)
        var wifi = wired
        wifi.interfaces = ["en1"]
        #expect(harness.engine.pathUpdate(wifi, now: harness.at(1))?.drops.isEmpty == true)
        let effects = harness.engine.tick(now: harness.at(2.5))
        #expect(effects.drops == [1])
        #expect(effects.releases.isEmpty)
    }

    /// Past the global budget of held bytes, a name is settled from what has arrived instead of waiting.
    @Test func heldBytesBudgetSettlesNamesEarly() {
        var limits = FilterEngine<Int>.Limits()
        limits.heldBytesBudget = 10
        let harness = Harness(limits: limits)
        harness.send(.blockListed, at: 0)
        #expect(harness.open(1, Harness.unnamed, at: 0) == .inspect)
        #expect(harness.data(1, Harness.partialRequest, at: 0) == .pass(Harness.partialRequest.count))
    }

    @Test func heldBytesAreCountedAndReleased() {
        let harness = Harness()
        harness.send(.blockListed, at: 0)
        #expect(harness.open(1, Harness.unnamed, at: 0) == .inspect)
        _ = harness.data(1, Harness.partialRequest, at: 0)
        #expect(harness.engine.lock.withLockUnchecked { $0.table.heldBytes } == Harness.partialRequest.count)
        _ = harness.data(1, Harness.request("x.test"), at: 0)
        #expect(harness.engine.lock.withLockUnchecked { $0.table.heldBytes } == 0)
    }

    @Test func storageWritesAreOrdered() {
        let harness = Harness()
        let snapshot = GuardSnapshot.unconfigured
        let data = (try? JSONEncoder().encode(snapshot)) ?? Data()
        let first = harness.engine.apply(FilterCore.prepare(data), data: data, connection: 1, now: harness.at(0))
        let second = harness.engine.apply(nil, data: Data(), connection: 1, now: harness.at(1))
        #expect(first.sequence < second.sequence)
        #expect(second.persist == .clearSnapshot)
    }
}
