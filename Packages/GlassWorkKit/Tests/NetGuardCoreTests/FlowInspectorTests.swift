import Foundation
@testable import NetGuardCore
import Testing

struct FlowInspectorTests {
    let now = Date(timeIntervalSince1970: 1_000_000)

    func decider(_ mode: BlockMode, blocked: Bool = true) -> FlowDecider {
        FlowDecider(snapshot: GuardSnapshot(
            revision: 1, enabled: true, blocked: blocked, reason: nil, mode: mode, rules: ["domain:listed.test"],
            exemptHosts: [], lastGoodCheckAt: now, freshnessSeconds: nil, appAbsentPolicy: .keepLast
        ))
    }

    func tracked(_ info: FlowInfo, _ decider: FlowDecider) -> TrackedFlow {
        TrackedFlow(info: info, flowClass: decider.classify(info), generation: 1)
    }

    let unnamed = FlowInfo(host: nil, remoteIP: "203.0.113.5", remotePort: 443, nameFinal: false)

    func hello(_ name: String) -> Data {
        let request = "GET / HTTP/1.1\r\nHost: \(name)\r\n\r\n"
        return Data(request.utf8)
    }

    func run(_ entry: inout TrackedFlow, _ decider: FlowDecider, outbound: Data?, offset: Int = 0)
        -> (FlowInspector.Step, Bool, DataDecision)
    {
        let (step, count) = FlowInspector.prepare(
            &entry, outbound: outbound.map { ($0, offset) }, refreshed: nil, decider: decider, generation: 1,
            resolveSource: { .other }
        )
        let decision = decider.dataDecision(for: entry.flowClass, now: now, appLastSeen: now, pathChangedAt: nil)
        return (step, count, decision)
    }

    @Test(arguments: [BlockMode.blockListed, .allowOnlyListed])
    func nameFromFirstBytesDecides(mode: BlockMode) {
        let decider = decider(mode)
        var listed = tracked(unnamed, decider)
        #expect(listed.flowClass == .awaitingName)
        let (_, _, listedDecision) = run(&listed, decider, outbound: hello("www.listed.test"))
        #expect(listed.info.host == "www.listed.test")
        #expect(listedDecision == (mode == .blockListed ? .drop : .pass))
        var other = tracked(unnamed, decider)
        let (_, _, otherDecision) = run(&other, decider, outbound: hello("other.test"))
        #expect(otherDecision == (mode == .blockListed ? .pass : .drop))
    }

    @Test func partialHelloWaitsWithoutPassingBytes() {
        let decider = decider(.blockListed)
        var entry = tracked(unnamed, decider)
        let (step, _, _) = run(&entry, decider, outbound: Data("GET / HTTP/1.1\r\nHo".utf8))
        #expect(step == .waitForBytes(19))
        #expect(entry.flowClass == .awaitingName)
    }

    @Test func undeterminedNameIsCountedOnceInBlockListed() {
        let decider = decider(.blockListed)
        var entry = tracked(unnamed, decider)
        let (_, counted, decision) = run(&entry, decider, outbound: Data([0x17, 0x03, 0x03, 0, 1, 0]))
        #expect(counted)
        #expect(decision == .pass)
        let (_, again, _) = run(&entry, decider, outbound: Data([1]), offset: 6)
        #expect(!again)
    }

    @Test func undeterminedNameIsPausedInAllowOnly() {
        let decider = decider(.allowOnlyListed)
        var entry = tracked(unnamed, decider)
        let (_, counted, decision) = run(&entry, decider, outbound: Data("SSH-2.0-x\r\n".utf8))
        #expect(!counted)
        #expect(decision == .drop)
    }

    @Test func dataInTheMiddleOfAFlowIsNotSniffed() {
        let decider = decider(.allowOnlyListed)
        var entry = tracked(unnamed, decider)
        let (_, _, decision) = run(&entry, decider, outbound: hello("listed.test"), offset: 100)
        #expect(entry.info.host == nil)
        #expect(decision == .drop)
    }

    @Test func inboundBeforeNameIsJudgedUnnamedButKeepsWaiting() {
        let decider = decider(.allowOnlyListed)
        var entry = tracked(unnamed, decider)
        let (_, _, decision) = run(&entry, decider, outbound: nil)
        #expect(decision == .drop)
        #expect(!entry.info.nameFinal)
        let (_, _, later) = run(&entry, decider, outbound: hello("listed.test"))
        #expect(later == .pass)
    }

    @Test func rulesChangeReclassifies() {
        let open = decider(.blockListed)
        var entry = tracked(FlowInfo(host: "listed.test", remoteIP: "203.0.113.5", remotePort: 443), open)
        #expect(entry.flowClass == .affected)
        let allowOnly = decider(.allowOnlyListed)
        _ = FlowInspector.prepare(
            &entry, outbound: nil, refreshed: nil, decider: allowOnly, generation: 2, resolveSource: { .other }
        )
        #expect(entry.flowClass == .unaffected)
        #expect(entry.generation == 2)
    }

    @Test func unconnectedUDPFollowsEachDestination() {
        let decider = decider(.allowOnlyListed)
        let info = FlowInfo(host: nil, remoteIP: nil, remotePort: 0, transport: .udp)
        var entry = tracked(info, decider)
        #expect(entry.followsEndpoint)
        func send(to address: String?, port: Int) -> DataDecision {
            _ = FlowInspector.prepare(
                &entry, outbound: (Data([1]), 0),
                refreshed: FlowInfo(host: nil, remoteIP: address, remotePort: port, transport: .udp),
                decider: decider, generation: 1, resolveSource: { .other }
            )
            return decider.dataDecision(for: entry.flowClass, now: now, appLastSeen: now, pathChangedAt: nil)
        }
        #expect(send(to: "224.0.0.251", port: 5353) == .pass)
        #expect(send(to: "203.0.113.9", port: 3478) == .drop) // STUN
        #expect(send(to: nil, port: 0) == .drop)
        #expect(send(to: "192.168.1.1", port: 5351) == .pass)
    }

    @Test func blockListedQuicWithoutNameIsDroppedWhileBlocked() {
        let decider = decider(.blockListed)
        let quic = FlowInfo(host: nil, remoteIP: "203.0.113.5", remotePort: 443, transport: .udp)
        var entry = tracked(quic, decider)
        let (_, counted, decision) = run(&entry, decider, outbound: Data([0xC0]))
        #expect(decision == .drop)
        #expect(counted)
    }
}
