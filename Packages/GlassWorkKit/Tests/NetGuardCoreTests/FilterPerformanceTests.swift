import Foundation
@testable import NetGuardCore
import Testing

/// Rough per-flow costs of the filter's hot path, printed for the record. The bounds are loose on purpose:
/// they only catch an order-of-magnitude regression, not machine noise.
struct FilterPerformanceTests {
    let now = Date(timeIntervalSince1970: 1_000_000)

    func decider() -> FlowDecider {
        let rules = (0 ..< 500).map { "domain:site\($0).example" } + ["keyword:tracker", "regexp:^ads[0-9]+\\."]
        return FlowDecider(snapshot: GuardSnapshot(
            revision: 1, enabled: true, blocked: true, reason: nil, mode: .allowOnlyListed, rules: rules,
            exemptHosts: ["www.cloudflare.com"], lastGoodCheckAt: now, freshnessSeconds: 60,
            appAbsentPolicy: .block, dnsResolvers: ["192.0.2.53"]
        ))
    }

    func measure(_ label: String, iterations: Int, _ body: () -> Void) -> Double {
        let clock = ContinuousClock()
        let start = clock.now
        for _ in 0 ..< iterations {
            body()
        }
        let elapsed = clock.now - start
        let nanos = Double(elapsed.components.seconds) * 1e9 + Double(elapsed.components.attoseconds) / 1e9
        let perCall = nanos / Double(iterations)
        print("perf: \(label): \(Int(perCall)) ns")
        return perCall
    }

    @Test func classifyNewFlow() {
        let decider = decider()
        let flow = FlowInfo(host: "deep.sub.site250.example", remoteIP: "203.0.113.5", remotePort: 443)
        let perCall = measure("classify + decide new flow (500 rules)", iterations: 20000) {
            _ = decider.decide(flow, now: now, appLastSeen: now)
        }
        #expect(perCall < 200_000)
    }

    @Test func judgeDataOfAClassifiedFlow() {
        let decider = decider()
        let perCall = measure("data decision for a classified flow", iterations: 200_000) {
            _ = decider.dataDecision(for: .affected, now: now, appLastSeen: now, pathChangedAt: nil)
        }
        #expect(perCall < 20000)
    }

    @Test func sniffClientHello() {
        // A ClientHello with SNI, built once.
        let name = Array("www.site42.example".utf8)
        var body = Data([0x03, 0x03]) + Data(repeating: 1, count: 32) + Data([0])
        body += Data([0x00, 0x20]) + Data(repeating: 0x13, count: 32) + Data([0x01, 0x00])
        let list = Data([0x00, 0x00, UInt8(name.count)]) + Data(name)
        let sni = Data([0x00, 0x00, 0x00, UInt8(list.count + 2), 0x00, UInt8(list.count)]) + list
        let padding = Data([0x00, 0x15, 0x01, 0x00]) + Data(repeating: 0, count: 256)
        let extensions = padding + sni
        body += Data([UInt8(extensions.count >> 8), UInt8(extensions.count & 0xFF)]) + extensions
        let handshake = Data([0x01, 0x00, UInt8(body.count >> 8), UInt8(body.count & 0xFF)]) + body
        let record = Data([0x16, 0x03, 0x01, UInt8(handshake.count >> 8), UInt8(handshake.count & 0xFF)]) + handshake
        #expect(ServerNameSniffer.sniff(record) == .name("www.site42.example"))
        let perCall = measure("SNI from a \(record.count)-byte ClientHello", iterations: 50000) {
            _ = ServerNameSniffer.sniff(record)
        }
        #expect(perCall < 50000)
    }
}
