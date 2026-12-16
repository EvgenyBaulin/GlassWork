import Foundation
@testable import NetGuardCore
import Testing

struct FlowInspectorTests {
    let now = Date(timeIntervalSince1970: 1_000_000)

    func decider(_ mode: BlockMode, blocked: Bool = true, fresh: Int? = nil, lastGood: Date? = nil) -> FlowDecider {
        FlowDecider(snapshot: GuardSnapshot(
            revision: 1, enabled: true, blocked: blocked, reason: nil, mode: mode, rules: ["domain:listed.test"],
            exemptHosts: [], lastGoodCheckAt: lastGood ?? now, freshnessSeconds: fresh, appAbsentPolicy: .keepLast
        ))
    }

    func tracked(_ info: FlowInfo, _ decider: FlowDecider) -> TrackedFlow {
        TrackedFlow(info: info, flowClass: decider.classify(info), generation: 1)
    }

    let unnamed = FlowInfo(host: nil, remoteIP: "203.0.113.5", remotePort: 443, nameFinal: false)

    func hello(_ name: String) -> Data {
        Data("GET / HTTP/1.1\r\nHost: \(name)\r\n\r\n".utf8)
    }

    struct Outcome {
        let step: FlowInspector.Step
        let decision: DataDecision
    }

    func run(
        _ entry: inout TrackedFlow,
        _ decider: FlowDecider,
        _ chunk: FlowInspector.Chunk,
        generation: UInt64 = 1
    ) -> Outcome {
        let step = FlowInspector.prepare(
            &entry, chunk, decider: decider, generation: generation, resolveSource: { .other }
        )
        let decision = decider.dataDecision(
            for: entry.flowClass, now: now, appLastSeen: now, pathChangedAt: nil,
            firstAuthorization: entry.firstAuthorization
        )
        return Outcome(step: step, decision: decision)
    }

    func out(_ bytes: Data, at offset: Int = 0) -> FlowInspector.Chunk {
        FlowInspector.Chunk(outbound: (bytes, offset))
    }

    @Test(arguments: [BlockMode.blockListed, .allowOnlyListed])
    func nameFromFirstBytesDecides(mode: BlockMode) {
        let decider = decider(mode)
        var listed = tracked(unnamed, decider)
        #expect(listed.flowClass == .awaitingName)
        let listedDecision = run(&listed, decider, out(hello("www.listed.test"))).decision
        #expect(listed.info.host == "www.listed.test")
        #expect(listed.nameFromBytes)
        #expect(listedDecision == (mode == .blockListed ? .drop : .pass))
        var other = tracked(unnamed, decider)
        #expect(run(&other, decider, out(hello("other.test"))).decision == (mode == .blockListed ? .pass : .drop))
    }

    @Test func partialHelloWaitsWithoutPassingBytes() {
        let decider = decider(.blockListed)
        var entry = tracked(unnamed, decider)
        #expect(run(&entry, decider, out(Data("GET / HTTP/1.1\r\nHo".utf8))).step == .waitForBytes(19))
        #expect(entry.flowClass == .awaitingName)
        #expect(entry.prefix.count == 18)
    }

    /// The system may show only the bytes after the held ones; the held prefix completes the name.
    @Test func incrementalChunksAreJoined() {
        let decider = decider(.blockListed)
        var entry = tracked(unnamed, decider)
        let request = hello("listed.test")
        #expect(run(&entry, decider, out(request.prefix(10))).step == .waitForBytes(11))
        let rest = run(&entry, decider, out(request.dropFirst(10), at: 10))
        #expect(rest.step == .ready)
        #expect(entry.info.host == "listed.test")
        #expect(rest.decision == .drop)
        #expect(entry.prefix.isEmpty)
    }

    /// Or it may show the held bytes again from the start, with more after them.
    @Test func replayedChunksAreJoined() {
        let decider = decider(.blockListed)
        var entry = tracked(unnamed, decider)
        let request = hello("listed.test")
        _ = run(&entry, decider, out(request.prefix(10)))
        #expect(run(&entry, decider, out(request)).decision == .drop)
    }

    @Test func aGapEndsTheAttempt() {
        let decider = decider(.allowOnlyListed)
        var entry = tracked(unnamed, decider)
        let request = hello("listed.test")
        _ = run(&entry, decider, out(request.prefix(10)))
        let outcome = run(&entry, decider, out(request.dropFirst(20), at: 20))
        #expect(entry.info.host == nil && entry.info.nameFinal)
        #expect(outcome.decision == .drop)
    }

    @Test func endOfDataSettlesTheName() {
        let decider = decider(.allowOnlyListed)
        var held = tracked(unnamed, decider)
        _ = run(&held, decider, out(Data("GET / HTTP/1.1\r\nHost: listed.test\r\n".utf8)))
        #expect(!held.info.nameFinal)
        // The head never completed: no name, so in allow-only mode the held bytes are not let out.
        #expect(run(&held, decider, FlowInspector.Chunk(outbound: nil, end: true)).decision == .drop)
        #expect(held.info.nameFinal)
    }

    @Test func undeterminedNameIsPausedInAllowOnly() {
        let decider = decider(.allowOnlyListed)
        var entry = tracked(unnamed, decider)
        #expect(run(&entry, decider, out(Data("SSH-2.0-x\r\n".utf8))).decision == .drop)
    }

    @Test func dataInTheMiddleOfAFlowIsNotSniffed() {
        let decider = decider(.allowOnlyListed)
        var entry = tracked(unnamed, decider)
        #expect(run(&entry, decider, out(hello("listed.test"), at: 100)).decision == .drop)
        #expect(entry.info.host == nil)
    }

    @Test func inboundBeforeNameIsJudgedUnnamedButKeepsWaiting() {
        let decider = decider(.allowOnlyListed)
        var entry = tracked(unnamed, decider)
        #expect(run(&entry, decider, FlowInspector.Chunk(outbound: nil)).decision == .drop)
        #expect(!entry.info.nameFinal)
        #expect(run(&entry, decider, out(hello("listed.test"))).decision == .pass)
    }

    /// A name learned from the first bytes is a first authorization: an expired good check pauses it,
    /// exactly as it would have paused the flow had the name been known at the start.
    @Test func firstAuthorizationAppliesFreshness() {
        let stale = decider(.blockListed, blocked: false, fresh: 60, lastGood: now - 120)
        var entry = tracked(unnamed, stale)
        #expect(stale.decide(unnamed, now: now, appLastSeen: now) == .inspect)
        #expect(run(&entry, stale, out(hello("listed.test"))).decision == .pause)
        // Once authorized, later data follows the existing-flow rules.
        entry.authorizationPending = false
        #expect(run(&entry, stale, out(Data([1]), at: 500)).decision == .pass)
    }

    @Test func rulesChangeReclassifies() {
        let open = decider(.blockListed)
        var entry = tracked(FlowInfo(host: "listed.test", remoteIP: "203.0.113.5", remotePort: 443), open)
        #expect(entry.flowClass == .affected)
        _ = run(&entry, decider(.allowOnlyListed), FlowInspector.Chunk(outbound: nil), generation: 2)
        #expect(entry.flowClass == .unaffected)
        #expect(entry.generation == 2)
    }

    @Test func unconnectedUDPFollowsEachDestination() {
        let decider = decider(.allowOnlyListed)
        var entry = tracked(FlowInfo(host: nil, remoteIP: nil, remotePort: 0, transport: .udp), decider)
        #expect(entry.followsEndpoint && entry.firstAuthorization)
        func send(to address: String?, port: Int) -> DataDecision {
            let destination = FlowInfo(host: nil, remoteIP: address, remotePort: port, transport: .udp)
            return run(&entry, decider, FlowInspector.Chunk(outbound: (Data([1]), 0), refreshed: destination)).decision
        }
        #expect(send(to: "224.0.0.251", port: 5353) == .pass)
        #expect(send(to: "203.0.113.9", port: 3478) == .drop) // STUN
        #expect(send(to: nil, port: 0) == .drop)
        #expect(send(to: "192.168.1.1", port: 5351) == .pass)
    }

    @Test func unconnectedUDPDatagramsAreFirstAuthorizations() {
        let stale = decider(.allowOnlyListed, blocked: false, fresh: 60, lastGood: now - 120)
        var entry = tracked(FlowInfo(host: nil, remoteIP: nil, remotePort: 0, transport: .udp), stale)
        let destination = FlowInfo(host: nil, remoteIP: "203.0.113.9", remotePort: 3478, transport: .udp)
        let chunk = FlowInspector.Chunk(outbound: (Data([1]), 0), refreshed: destination)
        #expect(run(&entry, stale, chunk).decision == .pause)
    }

    @Test func blockListedQuicWithoutNameIsDroppedWhileBlocked() {
        let decider = decider(.blockListed)
        var entry = tracked(FlowInfo(host: nil, remoteIP: "203.0.113.5", remotePort: 443, transport: .udp), decider)
        #expect(run(&entry, decider, out(Data([0xC0]))).decision == .drop)
    }
}

struct FlowTableTests {
    let decider = FlowDecider(snapshot: GuardSnapshot.unconfigured)

    func entry(_ host: String?, nameFinal: Bool = true, fromBytes: Bool = false) -> FlowTable<Int>.Entry {
        var flow = TrackedFlow(
            info: FlowInfo(host: host, remoteIP: "203.0.113.5", remotePort: 443, nameFinal: nameFinal),
            flowClass: .unaffected,
            generation: 0
        )
        flow.nameFromBytes = fromBytes
        return FlowTable<Int>.Entry(handle: 7, token: nil, flow: flow)
    }

    /// A sweep that started before a name was learned must not overwrite the entry with its older copy.
    @Test func staleCommitIsRefused() throws {
        var table = FlowTable<Int>(limit: 10)
        let id = UUID()
        let step1 = table.commit(id, entry(nil, nameFinal: false), expected: nil, decider: decider)
        #expect(step1)
        let swept = try #require(table[id])
        var learned = swept
        learned.flow.info.host = "listed.test"
        let step2 = table.commit(id, learned, expected: swept.revision, decider: decider)
        #expect(step2)
        var older = swept
        older.flow.flowClass = .affected
        let step3 = table.commit(id, older, expected: swept.revision, decider: decider)
        #expect(!step3)
        #expect(table[id]?.flow.info.host == "listed.test")
        let step4 = table.commit(id, entry("x"), expected: nil, decider: decider)
        #expect(!step4)
    }

    @Test func forgettingANameReadFromBytesDropsTheFlow() {
        var table = FlowTable<Int>(limit: 2)
        let named = UUID(), plain = UUID(), third = UUID(), fourth = UUID()
        table.commit(named, entry("listed.test", fromBytes: true), expected: nil, decider: decider)
        table.commit(plain, entry("given.test"), expected: nil, decider: decider)
        table.commit(third, entry("c.test"), expected: nil, decider: decider)
        #expect(table[named] == nil)
        #expect(table.takeEvicted() == [7])
        #expect(table.wasForgotten(named))
        table.commit(fourth, entry("d.test"), expected: nil, decider: decider)
        // A flow whose name the system gives can be rebuilt: forgotten without a drop.
        #expect(table.takeEvicted().isEmpty)
        #expect(!table.wasForgotten(plain))
    }

    /// An id stored again after removal is as young as its new entry: an older flow goes first.
    @Test func reStoredIdKeepsItsNewPlace() {
        var table = FlowTable<Int>(limit: 2)
        let first = UUID(), second = UUID(), third = UUID()
        table.commit(first, entry("a.test"), expected: nil, decider: decider)
        table.commit(second, entry("b.test"), expected: nil, decider: decider)
        table.remove(first)
        table.commit(first, entry("a.test"), expected: nil, decider: decider)
        table.commit(third, entry("c.test"), expected: nil, decider: decider)
        #expect(table[first] != nil)
        #expect(table[second] == nil)
        #expect(table[third] != nil)
    }

    @Test func unnamedFlowsAreCountedOnce() throws {
        var table = FlowTable<Int>(limit: 10)
        let id = UUID()
        table.commit(id, entry(nil), expected: nil, decider: decider)
        let stored = try #require(table[id])
        table.commit(id, stored, expected: stored.revision, decider: decider)
        #expect(table.undetermined == 1)
        table.commit(UUID(), entry("named.test"), expected: nil, decider: decider)
        #expect(table.undetermined == 1)
    }
}
