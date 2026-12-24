@testable import GlassWorkCore
import NetGuardCore
import Testing

struct ProxyExclusionTests {
    @Test(arguments: LocalProxyDetector.ports)
    func watchedPortIsNeitherProbedNorOffered(port: Int) async {
        let watched = ProxyEndpoint(host: "127.0.0.1", port: port)
        let detector = LocalProxyDetector(systemProxy: { nil }, probe: { endpoint, _ in
            #expect(endpoint != watched)
            return true
        })
        let detected = await detector.detect(excluding: watched)
        #expect(detected?.port == LocalProxyDetector.ports.first { $0 != port })
    }
}
