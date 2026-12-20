import Foundation
@testable import GlassWorkCore
import NetGuardCore
import Testing

struct LocalProxyDetectorTests {
    private func endpoint(_ port: Int) -> ProxyEndpoint { ProxyEndpoint(host: "127.0.0.1", port: port) }

    @Test func preferenceIsIndependentOfCompletionOrder() {
        let ports = [10808, 7890, 1080, 2080, 7891, 10809, 8080, 1087, 6152, 6153, 20170, 20171]
        #expect(LocalProxyDetector.ports == ports)
        for index in ports.indices {
            let listening = ports[index...].reversed().map(endpoint)
            #expect(LocalProxyDetector.preferred(in: listening) == endpoint(ports[index]))
        }
        #expect(LocalProxyDetector.preferred(in: []) == nil)
    }

    @Test func systemProxyWinsWithoutProbing() async {
        let system = ProxyEndpoint(host: "localhost", port: 4321)
        let detector = LocalProxyDetector(systemProxy: { system }, probe: { _, _ in
            Issue.record("The system proxy should be offered before probing ports")
            return false
        })
        #expect(await detector.detect() == system)
    }

    @Test func aSlowerSOCKSPortWinsOverHTTP() async {
        let recorder = ProbeRecorder(listening: [10808, 10809])
        let detector = LocalProxyDetector(systemProxy: { nil }, probe: { endpoint, timeout in
            if endpoint.port == 10808 { try? await Task.sleep(for: .milliseconds(20)) }
            return await recorder.probe(endpoint, timeout: timeout)
        })
        #expect(await detector.detect() == endpoint(10808))
        let calls = await recorder.calls
        #expect(calls.count == LocalProxyDetector.ports.count)
        #expect(calls.allSatisfy { $0.0.host == "127.0.0.1" && $0.1 <= .milliseconds(300) })
    }

    @Test func nothingListeningMeansNoProxy() async {
        let detector = LocalProxyDetector(systemProxy: { nil }, probe: { _, _ in false })
        #expect(await detector.detect() == nil)
    }

    @Test func failedWatchedSystemProxyDoesNotHideAnotherPort() async {
        let watched = endpoint(1080)
        let detector = LocalProxyDetector(systemProxy: { watched }, probe: { endpoint, _ in
            #expect(endpoint != watched)
            return endpoint.port == 10808
        })
        let detected = await detector.detect(excluding: watched)
        #expect(LocalProxyDetector.alternative(watched: watched, isDown: true, detected: detected) == endpoint(10808))
    }

    @Test func bothDownMeansNoHint() async {
        let watched = endpoint(1080)
        let detector = LocalProxyDetector(systemProxy: { nil }, probe: { _, _ in false })
        let detected = await detector.detect(excluding: watched)
        #expect(LocalProxyDetector.alternative(watched: watched, isDown: true, detected: detected) == nil)
    }

    @Test func aNonListeningSystemProxyIsNotAReplacement() async {
        let system = endpoint(7890)
        let detector = LocalProxyDetector(systemProxy: { system }, probe: { _, _ in false })
        #expect(await detector.detect(excluding: endpoint(1080)) == nil)
    }

    @Test func aHealthyOrUnwatchedProxyNeedsNoHint() {
        #expect(LocalProxyDetector
            .alternative(watched: endpoint(1080), isDown: false, detected: endpoint(10808)) == nil)
        #expect(LocalProxyDetector.alternative(watched: nil, isDown: true, detected: endpoint(10808)) == nil)
        #expect(LocalProxyDetector.alternative(watched: endpoint(1080), isDown: true, detected: endpoint(1080)) == nil)
    }
}

private actor ProbeRecorder {
    let listening: Set<Int>
    var calls: [(ProxyEndpoint, Duration)] = []

    init(listening: Set<Int>) { self.listening = listening }

    func probe(_ endpoint: ProxyEndpoint, timeout: Duration) -> Bool {
        calls.append((endpoint, timeout))
        return listening.contains(endpoint.port)
    }
}

struct ProxyEndpointInputTests {
    @Test(arguments: ["0", "65536", "-1", "+1080", "1080.0", "", " 1080", "abc"])
    func invalidPorts(port: String) {
        #expect(ProxyEndpoint.validated(host: "127.0.0.1", port: port) == nil)
    }

    @Test(arguments: ["", " ", "http://localhost", "local host", "host:1080", "host/path", "a..b", "-host"])
    func invalidHosts(host: String) {
        #expect(ProxyEndpoint.validated(host: host, port: "10808") == nil)
    }

    @Test(arguments: ["localhost", "127.0.0.1", "::1", "proxy.example.com"])
    func validHosts(host: String) {
        #expect(ProxyEndpoint.validated(host: host, port: "10808") == ProxyEndpoint(host: host, port: 10808))
    }

    @Test func addressIsUnambiguous() {
        #expect(ProxyEndpoint(host: "::1", port: 10808).displayAddress == "[::1]:10808")
    }
}
