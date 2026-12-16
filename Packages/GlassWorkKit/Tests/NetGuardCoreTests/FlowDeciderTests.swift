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

    func flow(
        _ host: String?,
        address: String? = "8.8.8.8",
        port: Int = 443,
        transport: FlowTransport = .tcp,
        source: FlowSource? = nil,
        nameFinal: Bool = true,
        inbound: Bool = false
    ) -> FlowInfo {
        FlowInfo(
            host: host, remoteIP: address, remotePort: port, transport: transport, inbound: inbound,
            source: source, nameFinal: nameFinal
        )
    }

    func decide(_ snapshot: GuardSnapshot, _ flowInfo: FlowInfo, seen: Date? = nil) -> FlowDecision {
        FlowDecider(snapshot: snapshot).decide(flowInfo, now: now, appLastSeen: seen ?? now)
    }

    // MARK: Decision table (both modes × name × transport × blocked)

    enum Name: CaseIterable { case listed, other, unknown, awaiting }

    /// What a flow to a public address should get.
    func expected(mode: BlockMode, name: Name, transport: FlowTransport, blocked: Bool) -> FlowDecision {
        guard blocked else { return .inspect }
        switch (mode, name) {
        case (_, .awaiting) where transport == .tcp: return .inspect
        case (.blockListed, .listed): return .drop
        case (.blockListed, .other): return .inspect
        case (.blockListed, _): return transport == .udp ? .drop : .inspect // QUIC without a name
        case (.allowOnlyListed, .listed): return .inspect
        case (.allowOnlyListed, _): return .drop
        }
    }

    @Test(arguments: [BlockMode.blockListed, .allowOnlyListed], [true, false])
    func decisionTable(mode: BlockMode, blocked: Bool) {
        let decider = FlowDecider(snapshot: snap(mode: mode, blocked: blocked))
        for name in Name.allCases {
            for transport in [FlowTransport.tcp, .udp] {
                let info = flow(
                    name == .listed ? "cp.cloudflare.com" : name == .other ? "example.com" : nil,
                    transport: transport,
                    nameFinal: name != .awaiting
                )
                let want = expected(mode: mode, name: name, transport: transport, blocked: blocked)
                #expect(decider.decide(info, now: now, appLastSeen: now) == want, "\(name) \(transport)")
                // Exempt addresses are always a final allow, whatever the name and transport.
                var lan = info
                lan.remoteIP = "192.168.1.20"
                #expect(decider.decide(lan, now: now, appLastSeen: now) == .allow, "lan \(name) \(transport)")
            }
        }
    }

    @Test(arguments: [BlockMode.blockListed, .allowOnlyListed])
    func dataDecisionsFollowState(mode: BlockMode) {
        let blocked = FlowDecider(snapshot: snap(mode: mode, blocked: true))
        let open = FlowDecider(snapshot: snap(mode: mode, blocked: false))
        let listed = flow("cp.cloudflare.com"), other = flow("example.com")
        let affected = mode == .blockListed ? listed : other
        let unaffected = mode == .blockListed ? other : listed
        func data(_ decider: FlowDecider, _ info: FlowInfo) -> DataDecision {
            decider.dataDecision(for: decider.classify(info), now: now, appLastSeen: now, pathChangedAt: nil)
        }
        #expect(data(blocked, affected) == .drop)
        #expect(data(blocked, unaffected) == .pass)
        #expect(data(open, affected) == .pass)
    }

    @Test func onlyExemptFlowsGetAFinalAllow() {
        // A flow allowed while protection is off or the host is not listed stays inspectable, so a later
        // block can still drop it.
        #expect(decide(snap(blocked: true, enabled: false), flow("cp.cloudflare.com")) == .inspect)
        #expect(decide(snap(blocked: false), flow("cp.cloudflare.com")) == .inspect)
        #expect(decide(snap(blocked: true), flow("example.com")) == .inspect)
    }

    @Test func classifyIsTimeIndependent() {
        let decider = FlowDecider(snapshot: snap(mode: .allowOnlyListed, blocked: true))
        #expect(decider.classify(flow("example.com")) == .affected)
        #expect(decider.classify(flow("cp.cloudflare.com")) == .unaffected)
        #expect(decider.classify(flow(nil, nameFinal: false)) == .awaitingName)
        #expect(decider.classify(flow(nil, transport: .udp, nameFinal: false)) == .affected)
        #expect(decider.classify(flow("x", address: "10.1.1.1")) == .exempt)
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
        #expect(decide(snapshot, flow(nil, address: address, inbound: true)) == .allow)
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

    // MARK: DNS (B5)

    @Test func dnsIsExemptOnlyToSystemResolvers() {
        var snapshot = snap(mode: .allowOnlyListed, blocked: true)
        snapshot.dnsResolvers = ["1.1.1.1", "2606:4700:4700::1111"]
        let decider = FlowDecider(snapshot: snapshot)
        func dns(_ address: String, _ transport: FlowTransport = .udp) -> FlowDecision {
            decider.decide(flow(nil, address: address, port: 53, transport: transport), now: now, appLastSeen: now)
        }
        #expect(dns("1.1.1.1") == .allow)
        #expect(dns("1.1.1.1", .tcp) == .allow)
        #expect(dns("2606:4700:4700:0:0:0:0:1111") == .allow)
        #expect(dns("::ffff:1.1.1.1") == .allow)
        // Port 53 to anything else is ordinary traffic (DNS tunnels, other resolvers).
        #expect(dns("9.9.9.9") == .drop)
        #expect(dns("9.9.9.9", .tcp) == .drop)
        #expect(decider.decide(flow("example.com", address: "1.1.1.1", port: 443), now: now, appLastSeen: now) == .drop)
    }

    @Test func systemResolverProcessIsExempt() {
        let decider = FlowDecider(snapshot: snap(mode: .allowOnlyListed, blocked: true))
        let query = flow(nil, address: "9.9.9.9", port: 53, transport: .udp)
        #expect(decider.decide(query, now: now, appLastSeen: now, resolveSource: { .systemResolver }) == .allow)
        #expect(decider.decide(query, now: now, appLastSeen: now, resolveSource: { .other }) == .drop)
        #expect(decider.decide(query, now: now, appLastSeen: now, resolveSource: { .thisApp }) == .drop)
        // Only plain DNS: the resolver's DNS over HTTPS or TLS follows the rules.
        for port in [443, 853] {
            let encrypted = flow(nil, address: "9.9.9.9", port: port)
            #expect(decider.decide(encrypted, now: now, appLastSeen: now, resolveSource: { .systemResolver }) == .drop)
        }
    }

    @Test func sourceIsResolvedOnlyWhenItMatters() {
        let decider = FlowDecider(snapshot: snap(mode: .blockListed, blocked: true))
        var calls = 0
        _ = decider.classify(flow("example.com")) { calls += 1; return .other }
        _ = decider.classify(flow("x", address: "10.0.0.1")) { calls += 1; return .other }
        #expect(calls == 0)
        _ = decider.classify(flow("cp.cloudflare.com")) { calls += 1; return .other }
        #expect(calls == 1)
    }

    // MARK: Country-check hosts (B6)

    @Test func checkHostsExemptOnlyForThisAppOverHTTPS() {
        let snapshot = snap(mode: .allowOnlyListed, blocked: true)
        let decider = FlowDecider(snapshot: snapshot)
        func decide(_ info: FlowInfo, _ source: FlowSource) -> FlowDecision {
            decider.decide(info, now: now, appLastSeen: now, resolveSource: { source })
        }
        #expect(decide(flow("API.IPCheck.Example."), .thisApp) == .allow)
        #expect(decide(flow("api.ipcheck.example"), .other) == .drop)
        #expect(decide(flow("api.ipcheck.example", port: 80), .thisApp) == .drop)
        #expect(decide(flow("api.ipcheck.example", transport: .udp), .thisApp) == .drop)
        #expect(decide(flow("sub.api.ipcheck.example"), .thisApp) == .drop)
    }

    // MARK: Names

    @Test func hostNormalized() {
        #expect(decide(snap(blocked: true), flow("CP.Cloudflare.COM.")) == .drop)
        let snapshot = snap(blocked: true, rules: ["full:пример.рф"])
        #expect(decide(snapshot, flow("xn--e1afmkfd.xn--p1ai")) == .drop)
        #expect(decide(snapshot, flow("ПРИМЕР.рф.")) == .drop)
    }

    @Test func undeterminedNamesAreCountedInBlockListedOnly() {
        let blockListed = FlowDecider(snapshot: snap(blocked: false))
        let unnamed = flow(nil)
        #expect(blockListed.isUndeterminedName(unnamed, class: blockListed.classify(unnamed)))
        #expect(!blockListed.isUndeterminedName(flow("a.com"), class: .unaffected))
        #expect(!blockListed.isUndeterminedName(flow(nil, inbound: true), class: .unaffected))
        #expect(!blockListed.isUndeterminedName(unnamed, class: .exempt))
        let allowOnly = FlowDecider(snapshot: snap(mode: .allowOnlyListed))
        #expect(!allowOnly.isUndeterminedName(unnamed, class: allowOnly.classify(unnamed)))
    }

    // MARK: Unconnected UDP (B1) and inbound flows (B4)

    @Test func unconnectedUDPIsInspectedNotAllowed() {
        let allowOnly = FlowDecider(snapshot: snap(mode: .allowOnlyListed, blocked: true))
        let unconnected = flow(nil, address: nil, port: 0, transport: .udp)
        #expect(unconnected.unconnected)
        #expect(allowOnly.decide(unconnected, now: now, appLastSeen: now) == .inspect)
        #expect(allowOnly.dataDecision(
            for: allowOnly.classify(unconnected), now: now, appLastSeen: now, pathChangedAt: nil
        ) == .drop)
        // The resolver's unconnected sockets are judged per datagram too (exempt only to port 53).
        #expect(allowOnly
            .decide(unconnected, now: now, appLastSeen: now, resolveSource: { .systemResolver }) == .inspect)
        let blockListed = FlowDecider(snapshot: snap(mode: .blockListed, blocked: true))
        #expect(blockListed.decide(unconnected, now: now, appLastSeen: now) == .inspect)
        // Once a datagram shows its destination, that decides.
        var sent = unconnected
        sent.remoteIP = "224.0.0.251"
        sent.remotePort = 5353
        #expect(allowOnly.classify(sent) == .exempt)
        sent.remoteIP = "203.0.113.9"
        sent.remotePort = 3478
        #expect(allowOnly.classify(sent) == .affected)
    }

    @Test func inboundFlowsAreAffectedUnlessExempt() {
        let allowOnly = FlowDecider(snapshot: snap(mode: .allowOnlyListed, blocked: true))
        let fromInternet = flow(nil, address: "203.0.113.9", port: 51000, inbound: true)
        let fromLAN = flow(nil, address: "10.0.0.9", port: 51000, inbound: true)
        #expect(allowOnly.decide(fromInternet, now: now, appLastSeen: now) == .drop)
        #expect(allowOnly.decide(fromLAN, now: now, appLastSeen: now) == .allow)
        // An inbound flow never waits for a name.
        #expect(allowOnly.classify(flow(nil, address: "203.0.113.9", nameFinal: false, inbound: true)) == .affected)
    }

    // MARK: Time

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
        #expect(decider.decide(host, now: now, appLastSeen: now - 7) == .drop)
        #expect(decider.decide(host, now: now, appLastSeen: now - 6) == .inspect)
        #expect(decider.decide(host, now: now, appLastSeen: nil) == .drop)
        let keepLastDecider = FlowDecider(snapshot: snap(policy: .keepLast))
        #expect(keepLastDecider.decide(host, now: now, appLastSeen: now - 31) == .inspect)
        #expect(keepLastDecider.decide(host, now: now, appLastSeen: nil) == .inspect)
        #expect(FlowDecider.appAbsentAfter == 6)
    }

    @Test func pathChangePausesUntilNewerGoodCheck() {
        let host = flow("cp.cloudflare.com")
        let decider = FlowDecider(snapshot: snap(lastGood: now - 10))
        #expect(decider.decide(host, now: now, appLastSeen: now, pathChangedAt: now - 5) == .pauseForFreshCheck)
        #expect(decider.decide(host, now: now, appLastSeen: now, pathChangedAt: now - 20) == .inspect)
        // Unaffected flows are not held by a network change.
        #expect(decider.decide(flow("example.com"), now: now, appLastSeen: now, pathChangedAt: now - 5) == .inspect)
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

    // MARK: Hardening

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
        #expect(decider.dataDecision(for: .affected, now: now, appLastSeen: now + 5, pathChangedAt: nil) == .drop)
        #expect(decider.decide(host, now: now, appLastSeen: now) == .inspect)
    }

    @Test func ipLiteralHostExemptWithoutRemoteIP() {
        let snapshot = snap(mode: .allowOnlyListed, blocked: true)
        #expect(decide(snapshot, flow("192.168.1.10", address: nil)) == .allow)
        #expect(decide(snapshot, flow("fe80::1%en0", address: nil)) == .allow)
        #expect(decide(snapshot, flow("8.8.8.8", address: nil)) == .drop)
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

struct AmbiguousRequestTests {
    private func decider(_ mode: BlockMode) -> FlowDecider {
        FlowDecider(snapshot: GuardSnapshot(
            revision: 1, enabled: true, blocked: false, reason: nil, mode: mode, rules: ["domain:listed.test"],
            exemptHosts: [], lastGoodCheckAt: nil, freshnessSeconds: nil, appAbsentPolicy: .keepLast
        ))
    }

    private func flow(_ names: [String]) -> FlowInfo {
        var info = FlowInfo(host: nil, remoteIP: "203.0.113.9", remotePort: 8080)
        info.ambiguousNames = names
        return info
    }

    /// A request that may go to any of its names passes block-listed mode only when none is listed, and
    /// is never taken as listed in allow-only mode.
    @Test func ambiguousRequestsAreAffectedUnlessProvenUnlisted() {
        let blockListed = decider(.blockListed)
        #expect(blockListed.classify(flow(["a.test", "b.test"])) == .unaffected)
        #expect(blockListed.classify(flow(["a.test", "listed.test"])) == .affected)
        #expect(blockListed.classify(flow([])) == .affected)
        #expect(decider(.allowOnlyListed).classify(flow(["listed.test"])) == .affected)
        #expect(!blockListed.isUndeterminedName(flow(["a.test"]), class: .unaffected))
    }
}
