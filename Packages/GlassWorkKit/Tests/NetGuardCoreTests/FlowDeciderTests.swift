import Foundation
@testable import NetGuardCore
import Testing

struct FlowDeciderTests {
    let now = Date(timeIntervalSince1970: 1_000_000)

    func snap(
        mode: BlockMode = .blockListed,
        blocked: Bool = false,
        enabled: Bool = true,
        rules: [String] = ["full:cp.cloudflare.com"],
        exempt: [String] = ["api.ipcheck.example"],
        lastGood: Date? = nil,
        fresh: Int? = nil,
        policy: AppAbsentPolicy = .keepLast
    ) -> GuardSnapshot {
        GuardSnapshot(
            revision: 1,
            enabled: enabled,
            blocked: blocked,
            reason: nil,
            mode: mode,
            rules: rules,
            exemptHosts: exempt,
            lastGoodCheckAt: lastGood,
            freshnessSeconds: fresh,
            appAbsentPolicy: policy
        )
    }

    func flow(_ host: String?, address: String? = "8.8.8.8", port: Int = 443) -> FlowInfo {
        FlowInfo(host: host, remoteIP: address, remotePort: port)
    }

    func decide(_ snapshot: GuardSnapshot, _ flowInfo: FlowInfo, seen: Date? = nil) -> FlowDecision {
        FlowDecider(snapshot: snapshot).decide(flowInfo, now: now, appLastSeen: seen ?? now)
    }

    @Test func blockListedDropsListed() {
        #expect(decide(snap(blocked: true), flow("cp.cloudflare.com")) == .drop)
    }

    @Test func blockListedAllowsOthers() {
        #expect(decide(snap(blocked: true), flow("example.com")) == .allow)
    }

    @Test func allowOnlyDropsOthers() {
        #expect(decide(snap(mode: .allowOnlyListed, blocked: true), flow("example.com")) == .drop)
    }

    @Test func allowOnlyAllowsListed() {
        #expect(decide(snap(mode: .allowOnlyListed, blocked: true), flow("cp.cloudflare.com")) == .allow)
    }

    @Test func unknownHostBlockListedAllowed() {
        #expect(decide(snap(blocked: true), flow(nil)) == .allow)
    }

    @Test func unknownHostAllowOnlyDropped() {
        #expect(decide(snap(mode: .allowOnlyListed, blocked: true), flow(nil)) == .drop)
    }

    @Test func disabledAllows() {
        #expect(decide(snap(blocked: true, enabled: false), flow("cp.cloudflare.com")) == .allow)
    }

    @Test(arguments: [
        "127.0.0.1",
        "192.168.1.5",
        "10.0.0.1",
        "172.20.0.1",
        "169.254.1.1",
        "fd00::1",
        "224.0.0.251",
        "::1",
        "fe80::1%en0",
        "ff02::fb",
        "::ffff:192.168.1.5",
        "::ffff:127.0.0.1"
    ])
    func exemptIPs(address: String) {
        let snapshot = snap(mode: .allowOnlyListed, blocked: true)
        #expect(decide(snapshot, flow("example.com", address: address)) == .allow)
    }

    @Test func exemptPortHost() {
        let snapshot = snap(mode: .allowOnlyListed, blocked: true)
        #expect(decide(snapshot, flow("example.com", port: 53)) == .allow)
        #expect(decide(snapshot, flow("API.IPCheck.Example.", port: 443)) == .allow)
        #expect(decide(snapshot, flow("sub.api.ipcheck.example", port: 443)) == .drop)
    }

    @Test func nonExempt() {
        for address in [
            "8.8.8.8",
            "172.32.0.1",
            "172.15.0.1",
            "2001:4860::1",
            "::ffff:8.8.8.8",
            "garbage",
            "2606:4700::1",
        ] {
            #expect(!AddressExemptions.isExempt(address: address), "\(address)")
        }
        #expect(decide(snap(mode: .allowOnlyListed, blocked: true), flow("example.com", address: "8.8.8.8")) == .drop)
    }

    @Test func hostNormalized() {
        #expect(decide(snap(blocked: true), flow("CP.Cloudflare.COM.")) == .drop)
        let snapshot = snap(blocked: true, rules: ["full:пример.рф"])
        #expect(decide(snapshot, flow("xn--e1afmkfd.xn--p1ai")) == .drop)
        #expect(decide(snapshot, flow("ПРИМЕР.рф.")) == .drop)
    }

    @Test func staleCheckPauses() {
        let host = flow("cp.cloudflare.com")
        #expect(decide(snap(lastGood: now - 61, fresh: 60), host) == .pauseForFreshCheck)
        #expect(decide(snap(lastGood: nil, fresh: 60), host) == .pauseForFreshCheck)
        #expect(decide(snap(lastGood: now - 59, fresh: 60), host) == .inspect)
        #expect(decide(snap(lastGood: now - 61, fresh: nil), host) == .inspect)
    }

    @Test func appAbsentBlocks() {
        let host = flow("cp.cloudflare.com")
        let decider = FlowDecider(snapshot: snap(policy: .block))
        #expect(decider.decide(host, now: now, appLastSeen: now - 31) == .drop)
        #expect(decider.decide(host, now: now, appLastSeen: now - 30) == .inspect)
        #expect(decider.decide(host, now: now, appLastSeen: nil) == .drop)
        let keepLastDecider = FlowDecider(snapshot: snap(policy: .keepLast))
        #expect(keepLastDecider.decide(host, now: now, appLastSeen: now - 31) == .inspect)
        #expect(keepLastDecider.decide(host, now: now, appLastSeen: nil) == .inspect)
        #expect(FlowDecider.appAbsentAfter == 30)
    }

    @Test func outboundDropWhenBlocked() {
        let decider = FlowDecider(snapshot: snap(blocked: true))
        #expect(decider.shouldDropOutbound(flow("cp.cloudflare.com"), now: now, appLastSeen: now))
        #expect(!decider.shouldDropOutbound(flow("example.com"), now: now, appLastSeen: now))
        #expect(!decider.shouldDropOutbound(flow("cp.cloudflare.com", port: 53), now: now, appLastSeen: now))
        let ok = FlowDecider(snapshot: snap(blocked: false))
        #expect(!ok.shouldDropOutbound(flow("cp.cloudflare.com"), now: now, appLastSeen: now))
    }

    @Test func pausedFlowsExpire() {
        var pausedFlows = PausedFlows<String>()
        let start = now
        pausedFlows.add("a", at: start)
        pausedFlows.add("b", at: start + 3)
        #expect(pausedFlows.expired(now: start + 5.1) == ["a"])
        #expect(pausedFlows.expired(now: start + 5.1) == [])
        #expect(pausedFlows.drainAll() == ["b"])
        #expect(pausedFlows.drainAll() == [])
    }

    @Test func pausedFlowsBoundaryAndSubSecond() {
        var pausedFlows = PausedFlows<Int>()
        pausedFlows.add(1, at: now)
        #expect(pausedFlows.expired(now: now + 5) == [])
        #expect(pausedFlows.expired(now: now + 1.4, timeout: .milliseconds(1500)) == [])
        #expect(pausedFlows.expired(now: now + 1.6, timeout: .milliseconds(1500)) == [1])
    }

    // MARK: Hardening (Task 8)

    @Test func broadcastExempt() {
        #expect(AddressExemptions.isExempt(address: "255.255.255.255"))
        #expect(!AddressExemptions.isExempt(address: "255.255.255.254"))
        #expect(decide(snap(mode: .allowOnlyListed, blocked: true), flow("example.com", address: "255.255.255.255")) ==
            .allow)
    }

    @Test func futureLastGoodIsStale() {
        let host = flow("cp.cloudflare.com")
        #expect(decide(snap(lastGood: now + 10, fresh: 60), host) == .pauseForFreshCheck)
        #expect(decide(snap(lastGood: now, fresh: 60), host) == .inspect)
    }

    @Test func futureAppLastSeenIsAbsent() {
        let host = flow("cp.cloudflare.com")
        let decider = FlowDecider(snapshot: snap(policy: .block))
        #expect(decider.decide(host, now: now, appLastSeen: now + 5) == .drop)
        #expect(decider.shouldDropOutbound(host, now: now, appLastSeen: now + 5))
        #expect(decider.decide(host, now: now, appLastSeen: now) == .inspect)
    }

    @Test func ipLiteralHostExemptWithoutRemoteIP() {
        let snapshot = snap(mode: .allowOnlyListed, blocked: true)
        #expect(decide(snapshot, flow("192.168.1.10", address: nil)) == .allow)
        #expect(decide(snapshot, flow("fe80::1%en0", address: nil)) == .allow)
        #expect(decide(snapshot, flow("8.8.8.8", address: nil)) == .drop)
    }

    @Test func unconnectedUDPWithoutEndpointAllowed() {
        let snapshot = snap(mode: .allowOnlyListed, blocked: true)
        #expect(decide(snapshot, flow(nil, address: nil, port: 0)) == .allow)
        #expect(!FlowDecider(snapshot: snapshot).shouldDropOutbound(
            flow(nil, address: nil, port: 0),
            now: now,
            appLastSeen: now
        ))
        // A known port without endpoint/host still falls under allowOnlyListed.
        #expect(decide(snapshot, flow(nil, address: nil, port: 443)) == .drop)
    }

    @Test func pausedFlowsDrainOlderThan() {
        var pausedFlows = PausedFlows<String>()
        pausedFlows.add("old", at: now)
        pausedFlows.add("young", at: now + 0.9)
        pausedFlows.add("old2", at: now + 0.5)
        #expect(pausedFlows.drain(olderThan: 0.25, now: now + 1) == ["old", "old2"])
        #expect(pausedFlows.count == 1)
        #expect(pausedFlows.drain(olderThan: 0.25, now: now + 1) == [])
        // Boundary: exactly `grace` old is drained.
        #expect(pausedFlows.drain(olderThan: 1, now: now + 1.9) == ["young"])
        #expect(pausedFlows.isEmpty)
    }

    @Test func negativeAgeIsExpired() {
        var pausedFlows = PausedFlows<String>()
        pausedFlows.add("future", at: now + 100) // wall clock jumped backwards after the add
        pausedFlows.add("fresh", at: now - 1)
        #expect(pausedFlows.expired(now: now) == ["future"])
        #expect(pausedFlows.count == 1)
    }

    @Test func negativeAgeIsDrained() {
        var pausedFlows = PausedFlows<String>()
        pausedFlows.add("future", at: now + 100)
        pausedFlows.add("young", at: now - 0.1)
        #expect(pausedFlows.drain(olderThan: 0.25, now: now) == ["future"])
        #expect(pausedFlows.count == 1)
    }
}
