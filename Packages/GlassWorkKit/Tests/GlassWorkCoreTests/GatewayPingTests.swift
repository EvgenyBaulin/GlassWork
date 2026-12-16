import Foundation
@testable import GlassWorkCore
import Testing

struct GatewayPingTests {
    @Test func readsTheGateway() throws {
        let output = try ProcessOutput(status: 0, stdout: textFixture("route-get-ifscope-en0-default.txt"), stderr: "")
        #expect(GatewayParser.gateway(output, interface: "en0") == "192.168.1.1")
    }

    @Test func tunnelRouteHasNoGateway() throws {
        let output = try ProcessOutput(status: 0, stdout: textFixture("route-get-vpn-default.txt"), stderr: "")
        #expect(GatewayParser.gateway(output, interface: "en0") == nil)
        #expect(GatewayParser.gateway(output, interface: "utun9") == nil)
    }

    @Test func anotherInterfaceHasNoGateway() throws {
        let output = try ProcessOutput(status: 0, stdout: textFixture("route-get-ifscope-en0-default.txt"), stderr: "")
        #expect(GatewayParser.gateway(output, interface: "en1") == nil)
    }

    @Test func missingInterfaceHasNoGateway() {
        let output = ProcessOutput(status: 0, stdout: "    gateway: 192.168.1.1\n", stderr: "")
        #expect(GatewayParser.gateway(output, interface: "en0") == nil)
    }

    @Test func noDefaultRouteHasNoGateway() {
        let output = ProcessOutput(status: 1, stdout: "", stderr: "route: writing to routing socket: not in table\n")
        #expect(GatewayParser.gateway(output, interface: "en0") == nil)
    }

    @Test func measuresTheGateway() async throws {
        let route = try textFixture("route-get-ifscope-en0-default.txt")
        let reply = try textFixture("ping-gateway-reply.txt")
        let runner = FakeRunner { path, _ in
            ProcessOutput(status: 0, stdout: path == "/sbin/route" ? route : reply, stderr: "")
        }
        #expect(await GatewayPingCollector(runner: runner).read(interface: "en0") == 3.812)
        #expect(runner.calls == [
            ["/sbin/route", "-n", "get", "-ifscope", "en0", "default"],
            ["/sbin/ping", "-n", "-c", "1", "-t", "1", "-b", "en0", "--", "192.168.1.1"],
        ])
    }

    @Test func ethernetProbeIsBoundEvenWhenTheRouterIsSharedWithWiFi() async throws {
        let route = try textFixture("route-get-ifscope-en0-default.txt")
            .replacingOccurrences(of: "en0", with: "en42")
        let reply = try textFixture("ping-gateway-reply.txt")
        let runner = FakeRunner { path, _ in
            ProcessOutput(status: 0, stdout: path == "/sbin/route" ? route : reply, stderr: "")
        }
        #expect(await GatewayPingCollector(runner: runner).read(interface: "en42") == 3.812)
        #expect(runner.calls == [
            ["/sbin/route", "-n", "get", "-ifscope", "en42", "default"],
            ["/sbin/ping", "-n", "-c", "1", "-t", "1", "-b", "en42", "--", "192.168.1.1"],
        ])
    }

    @Test func timeoutShowsNothing() async throws {
        let route = try textFixture("route-get-ifscope-en0-default.txt")
        let timeout = try textFixture("ping-timeout.txt")
        let runner = FakeRunner { path, _ in
            let isRoute = path == "/sbin/route"
            return ProcessOutput(status: isRoute ? 0 : 2, stdout: isRoute ? route : timeout, stderr: "")
        }
        #expect(await GatewayPingCollector(runner: runner).read(interface: "en0") == nil)
    }

    @Test func withoutARouteNothingIsPinged() async {
        let runner = FakeRunner { _, _ in ProcessOutput(status: 1, stdout: "", stderr: "not in table") }
        #expect(await GatewayPingCollector(runner: runner).read(interface: "en0") == nil)
        #expect(runner.calls.count == 1)
    }

    @Test(arguments: ["route-get-vpn-default.txt", "route-get-ifscope-en0-default.txt"])
    func anotherInterfaceIsNeverPinged(fixture: String) async throws {
        let route = try textFixture(fixture)
        let runner = FakeRunner { _, _ in ProcessOutput(status: 0, stdout: route, stderr: "") }

        #expect(await GatewayPingCollector(runner: runner).read(interface: "en1") == nil)
        #expect(runner.calls == [["/sbin/route", "-n", "get", "-ifscope", "en1", "default"]])
    }

    @Test(arguments: [nil, "", "-en0", "en 0", "en0\n", "en0;id", "$(id)", "en_0", "én0"] as [String?])
    func invalidInterfaceNeverReachesTheCommand(interface: String?) async {
        let runner = FakeRunner { _, _ in ProcessOutput(status: 0, stdout: "", stderr: "") }

        #expect(await GatewayPingCollector(runner: runner).read(interface: interface) == nil)
        #expect(runner.calls.isEmpty)
    }
}
