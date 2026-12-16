import Foundation

public enum GatewayParser {
    /// The gateway of the scoped default route, only when its interface matches the requested one.
    public static func gateway(_ output: ProcessOutput, interface: String) -> String? {
        guard output.status == 0,
              let routeInterface = output.stdout.firstMatch(of: /(?m)^[ \t]*interface:[ \t]*(\S+)[ \t]*$/),
              routeInterface.1 == interface,
              let match = output.stdout.firstMatch(of: /(?m)^\s*gateway:\s*(\S+)\s*$/)
        else { return nil }
        return String(match.1)
    }
}

/// Round-trip time to the router through the requested physical interface.
public struct GatewayPingCollector: Sendable {
    private let runner: ProcessRunning

    public init(runner: ProcessRunning) {
        self.runner = runner
    }

    /// Milliseconds, or nil when there is no route, no reply or the gateway is not a plain IPv4/host name.
    public func read(interface: String?) async -> Double? {
        guard let interface, interface.wholeMatch(of: /[a-zA-Z0-9]+/) != nil else { return nil }
        let arguments = ["-n", "get", "-ifscope", interface, "default"]
        guard let output = try? await runner.run("/sbin/route", arguments: arguments, timeout: 3),
              let gateway = GatewayParser.gateway(output, interface: interface)
        else { return nil }
        if case let .reply(milliseconds) = await PingCollector(runner: runner).read(
            host: gateway, timeoutSeconds: 1, interface: interface
        ) {
            return milliseconds
        }
        return nil
    }
}
