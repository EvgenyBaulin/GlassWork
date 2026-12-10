@testable import NetGuardCore
import Testing

struct WatchTests {
    @Test func tunnelLostWhenRouteLeavesUtun() {
        let baseline = DefaultRoute(interfaceName: "utun4", isTunnel: true)
        let current = DefaultRoute(interfaceName: "en0", isTunnel: false)
        #expect(TunnelRule.isLost(baseline: baseline, current: current))
    }

    @Test func tunnelSameInterface() {
        let baseline = DefaultRoute(interfaceName: "utun4", isTunnel: true)
        #expect(!TunnelRule.isLost(baseline: baseline, current: baseline))
    }

    @Test func noBaselineTunnel() {
        let baseline = DefaultRoute(interfaceName: "en0", isTunnel: false)
        let current = DefaultRoute(interfaceName: "en1", isTunnel: false)
        #expect(!TunnelRule.isLost(baseline: baseline, current: current))
    }

    @Test func nilBaseline() {
        #expect(!TunnelRule.isLost(baseline: nil, current: DefaultRoute(interfaceName: "en0", isTunnel: false)))
    }

    @Test func unsatisfiedPathLostFromTunnel() {
        let baseline = DefaultRoute(interfaceName: "utun4", isTunnel: true)
        #expect(TunnelRule.isLost(baseline: baseline, current: DefaultRoute(interfaceName: nil, isTunnel: false)))
    }

    @Test func proxyTripsAfterTwo() {
        var health = ProxyHealth()
        #expect(health.record(success: false) == nil)
        #expect(health.record(success: false) == .down)
        #expect(health.record(success: false) == nil)
    }

    @Test func proxyRecoversOnce() {
        var health = ProxyHealth()
        _ = health.record(success: false); _ = health.record(success: false)
        #expect(health.record(success: true) == .recovered)
        #expect(health.record(success: true) == nil)
    }

    @Test func singleFailureThenSuccess() {
        var health = ProxyHealth()
        #expect(health.record(success: false) == nil)
        #expect(health.record(success: true) == nil)
    }
}
