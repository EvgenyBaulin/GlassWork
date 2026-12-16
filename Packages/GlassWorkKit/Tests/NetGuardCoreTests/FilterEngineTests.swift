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
        fresh: Int? = nil,
        at seconds: TimeInterval
    )
        -> Engine.Effects
    {
        revision += 1
        let snapshot = GuardSnapshot(
            revision: revision, enabled: true, blocked: blocked, reason: nil, mode: mode, rules: rules,
            exemptHosts: [], lastGoodCheckAt: start, freshnessSeconds: fresh, appAbsentPolicy: .block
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
        at seconds: TimeInterval,
        whileDescribing: () -> Void = {}
    ) -> Engine.DataAction {
        let chunk = Engine.Chunk(handle: handle, id: id(handle), outbound: outbound, offset: offset, bytes: bytes)
        return engine.data(chunk, now: at(seconds)) {
            whileDescribing()
            return (info, nil)
        }.action
    }

    func remembered(_ handle: Int) -> Bool {
        engine.lock.withLockUnchecked { $0.table.wasForgotten(id(handle)) }
    }

    /// The first call sets the baseline path; each later one is a network change.
    func pathChange(at seconds: TimeInterval) {
        let path = PathSignature(
            satisfied: true, interfaces: ["en\(pathChanges)"], gateways: ["g"], ipv4: true, ipv6: false
        )
        pathChanges += 1
        _ = engine.pathUpdate(path, now: at(seconds))
    }

    private var pathChanges = 0

    var heldBytes: Int {
        engine.lock.withLockUnchecked { $0.table.heldBytes }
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
    /// A client sends part of a request and stops: at the deadline the flow is dropped, never taken as a
    /// flow without a name, since the rest of the request could still name a listed site.
    @Test(arguments: [BlockMode.blockListed, .allowOnlyListed])
    func incompleteNameIsDroppedAtTheDeadline(mode: BlockMode) {
        let harness = Harness()
        harness.send(mode, blocked: mode == .blockListed, at: 0)
        #expect(harness.open(1, Harness.unnamed, at: 0) == .inspect)
        #expect(harness.data(1, Harness.partialRequest, at: 0) == .wait(Harness.partialRequest.count + 1))
        #expect(harness.engine.tick(now: harness.at(1)).drops.isEmpty)
        #expect(harness.engine.tick(now: harness.at(2.5)).drops == [1])
        #expect(harness.heldBytes == 0)
        let rest = Data("st: listed.test\r\n\r\n".utf8)
        #expect(harness.data(1, rest, offset: Harness.partialRequest.count, at: 2.6) == .drop)
    }

    /// Inbound data while the name is still incomplete does not restart or end the wait.
    @Test func inboundDataDoesNotEndTheNameWait() {
        let harness = Harness()
        harness.send(.blockListed, at: 0)
        #expect(harness.open(1, Harness.unnamed, at: 0) == .inspect)
        _ = harness.data(1, Harness.partialRequest, at: 0)
        #expect(harness.data(1, Data("x".utf8), outbound: false, at: 1) == .pass(1))
        #expect(harness.engine.tick(now: harness.at(2.5)).drops == [1])
    }

    /// Past the global budget of held bytes, a flow with an incomplete name is dropped.
    @Test func incompleteNamePastTheBudgetIsDropped() {
        var limits = FilterEngine<Int>.Limits()
        limits.heldBytesBudget = 10
        let harness = Harness(limits: limits)
        harness.send(.blockListed, blocked: true, at: 0)
        #expect(harness.open(1, Harness.unnamed, at: 0) == .inspect)
        #expect(harness.data(1, Harness.partialRequest, at: 0) == .drop)
        let rest = Data("st: listed.test\r\n\r\n".utf8)
        #expect(harness.data(1, rest, offset: Harness.partialRequest.count, at: 0) == .drop)
        #expect(harness.heldBytes == 0)
    }

    /// Two callbacks that each fit the budget alone must not both be held: the check and the reservation
    /// happen together under the lock.
    @Test func heldBytesAreReservedUnderTheLock() {
        var limits = FilterEngine<Int>.Limits()
        limits.heldBytesBudget = 30
        let harness = Harness(limits: limits)
        harness.send(.blockListed, at: 0)
        #expect(harness.open(1, Harness.unnamed, at: 0) == .inspect)
        // Flow 2 is not tracked yet, so it is described outside the lock; flow 1 holds its bytes meanwhile.
        let second = harness.data(2, Harness.partialRequest, at: 0) {
            #expect(harness.data(1, Harness.partialRequest, at: 0) == .wait(Harness.partialRequest.count + 1))
        }
        #expect(second == .drop)
        #expect(harness.heldBytes == Harness.partialRequest.count)
    }

    @Test func heldBytesAreCountedAndReleased() {
        let harness = Harness()
        harness.send(.blockListed, at: 0)
        #expect(harness.open(1, Harness.unnamed, at: 0) == .inspect)
        _ = harness.data(1, Harness.partialRequest, at: 0)
        #expect(harness.heldBytes == Harness.partialRequest.count)
        _ = harness.data(1, Harness.request("x.test"), at: 0)
        #expect(harness.heldBytes == 0)
    }

    /// A request whose target may route elsewhere than its `Host` (here through an HTTP proxy) is treated
    /// as possibly going to a listed site: it is dropped while traffic is paused, in both modes.
    @Test(arguments: [BlockMode.blockListed, .allowOnlyListed])
    func untrustedRequestTargetIsAffected(mode: BlockMode) {
        let harness = Harness()
        harness.send(mode, blocked: true, at: 0)
        #expect(harness.open(1, Harness.unnamed, at: 0) == .inspect)
        let request = Data("GET ftp://listed.test/file HTTP/1.1\r\nHost: listed.test\r\n\r\n".utf8)
        #expect(harness.data(1, request, at: 0) == .drop)
    }

    /// Two applies whose writes run in the other order: the newer snapshot stays stored.
    @Test func storageWritesAreOrdered() throws {
        let harness = Harness()
        let older = try JSONEncoder().encode(GuardSnapshot.unconfigured)
        var newerSnapshot = GuardSnapshot.unconfigured
        newerSnapshot.revision += 1
        let newer = try JSONEncoder().encode(newerSnapshot)
        let first = harness.engine.apply(FilterCore.prepare(older), data: older, connection: 1, now: harness.at(0))
        let second = harness.engine.apply(FilterCore.prepare(newer), data: newer, connection: 1, now: harness.at(1))
        let stored = StoredSnapshots()
        let writer = SnapshotWriter { stored.writes.append($0) }
        #expect(writer.persist(second.persist, sequence: second.sequence))
        #expect(!writer.persist(first.persist, sequence: first.sequence))
        #expect(stored.writes == [.store(newer, configured: newerSnapshot.enabled)])
    }
}

/// Every way the filter drops a flow remembers it: a callback racing the asynchronous drop must not
/// rebuild the flow without the name read from its bytes and pass a chunk.
struct DroppedFlowTests {
    private static let more = Data("more".utf8)

    /// A flow whose name came from its bytes and is affected (listed, block-listed mode).
    private func namedFlow(_ harness: Harness, at seconds: TimeInterval = 0) {
        #expect(harness.open(1, Harness.unnamed, at: seconds) == .inspect)
        let request = Harness.request("listed.test")
        #expect(harness.data(1, request, at: seconds) == .pass(request.count))
    }

    @Test func sweepDropIsRemembered() {
        let harness = Harness()
        harness.send(.blockListed, at: 0)
        namedFlow(harness)
        #expect(harness.send(.blockListed, blocked: true, at: 1).drops == [1])
        harness.send(.blockListed, at: 2)
        #expect(harness.data(1, Self.more, offset: 40, at: 2) == .drop)
    }

    @Test func judgedDropIsRemembered() {
        let harness = Harness()
        harness.send(.blockListed, blocked: true, at: 0)
        #expect(harness.open(1, Harness.unnamed, at: 0) == .inspect)
        #expect(harness.data(1, Harness.request("listed.test"), at: 0) == .drop)
        harness.send(.blockListed, at: 1)
        #expect(harness.data(1, Self.more, offset: 40, at: 1) == .drop)
    }

    @Test func expiredPauseIsRemembered() {
        let harness = Harness()
        harness.send(.blockListed, at: 0)
        harness.pathChange(at: 0)
        namedFlow(harness)
        harness.pathChange(at: 1)
        #expect(harness.data(1, Self.more, offset: 40, at: 1) == .pause)
        harness.engine.heartbeat(connection: 1, now: harness.at(6.5))
        #expect(harness.engine.tick(now: harness.at(6.6)).expired.map(\.handle) == [1])
        #expect(harness.remembered(1))
        #expect(harness.data(1, Self.more, outbound: false, at: 6.7) == .drop)
    }

    @Test func pauseRedecidedToDropIsRemembered() {
        let harness = Harness()
        harness.send(.blockListed, at: 0)
        harness.pathChange(at: 0)
        namedFlow(harness)
        harness.pathChange(at: 1)
        #expect(harness.data(1, Self.more, offset: 40, at: 1) == .pause)
        let effects = harness.send(.blockListed, blocked: true, at: 2)
        #expect(effects.resumes.map(\.dataDecision) == [.drop])
        #expect(harness.remembered(1))
    }

    @Test func pausedDataDroppedWhenAStrictPauseBeginsIsRemembered() {
        let harness = Harness()
        harness.send(.allowOnlyListed, at: 0)
        harness.pathChange(at: 0)
        #expect(harness.open(1, Harness.named("other.test"), at: 0) == .inspect)
        #expect(harness.data(1, Self.more, info: Harness.named("other.test"), at: 0) == .pass(4))
        harness.pathChange(at: 1)
        #expect(harness.data(1, Self.more, offset: 4, info: Harness.named("other.test"), at: 1) == .pause)
        #expect(harness.engine.tick(now: harness.at(7)).expired.map(\.handle) == [1])
        #expect(harness.remembered(1))
    }

    /// At the end of the data a pause is a drop.
    @Test func endOfDataDropIsRemembered() {
        let harness = Harness()
        harness.send(.blockListed, at: 0)
        harness.pathChange(at: 0)
        namedFlow(harness)
        harness.pathChange(at: 1)
        #expect(harness.engine.complete(id: harness.id(1), outbound: true, now: harness.at(1)) == .drop)
        #expect(harness.data(1, Self.more, outbound: false, at: 1.1) == .drop)
    }

    /// Past 4096 remembered flows the oldest is let go, never one dropped just now.
    @Test func rememberedFlowsAreLetGoOldestFirst() {
        var table = FlowTable<Int>(limit: 10)
        let ids = (0 ... FlowTable<Int>.forgottenLimit).map { _ in UUID() }
        for id in ids {
            table.remember(id)
        }
        #expect(!table.wasForgotten(ids[0]))
        #expect(table.wasForgotten(ids[1]))
        #expect(table.wasForgotten(ids[ids.count - 1]))
    }
}

/// The outbound side closes while the name is still incomplete: it could have been a listed one, so the
/// flow is affected in both modes (dropped while traffic is paused).
struct IncompleteNameAtEndTests {
    @Test(arguments: [BlockMode.blockListed, .allowOnlyListed])
    func incompleteNameAtTheEndIsAffected(mode: BlockMode) {
        let harness = Harness()
        harness.send(mode, blocked: true, rules: ["domain:listed.com"], at: 0)
        #expect(harness.open(1, Harness.unnamed, at: 0) == .inspect)
        let head = Data("GET http://listed.com/ HTTP/1.1\r\nHost: listed.com\r\n".utf8)
        #expect(harness.data(1, head, at: 0) == .wait(head.count + 1))
        #expect(harness.engine.complete(id: harness.id(1), outbound: true, now: harness.at(0)) == .drop)
    }

    /// A flow that closes without sending anything has no name, as before.
    @Test func nothingSentHasNoName() {
        let harness = Harness()
        harness.send(.blockListed, blocked: true, at: 0)
        #expect(harness.open(1, Harness.unnamed, at: 0) == .inspect)
        #expect(harness.engine.complete(id: harness.id(1), outbound: true, now: harness.at(0)) == .keepInspecting)
    }
}

/// A server that speaks first passes a chunk before the name is read; the name, once read, is still the
/// flow's first authorization and gets the freshness rule.
struct ServerSpeaksFirstTests {
    @Test func freshnessStillAppliesWhenTheNameArrives() {
        let harness = Harness()
        harness.send(.blockListed, fresh: 10, at: 100)
        #expect(harness.open(1, Harness.unnamed, at: 100) == .inspect)
        #expect(harness.data(1, Data("220 hello".utf8), outbound: false, at: 100) == .pass(9))
        #expect(harness.data(1, Harness.request("listed.test"), at: 100) == .pause)
    }
}

private final class StoredSnapshots {
    var writes: [FilterCore.Persist] = []
}
