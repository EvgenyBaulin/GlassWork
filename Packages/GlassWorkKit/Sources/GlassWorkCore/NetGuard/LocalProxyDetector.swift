import NetGuardCore

/// Offers the system proxy first, then a listening loopback port. A TCP listener is only a candidate:
/// detection does not verify its protocol and never changes the endpoint being watched.
public struct LocalProxyDetector: Sendable {
    typealias Prober = @Sendable (ProxyEndpoint, Duration) async -> Bool

    /// SOCKS and mixed ports precede HTTP-only ports, regardless of connect completion order.
    static let ports = [10808, 7890, 1080, 2080, 7891, 10809, 8080, 1087, 6152, 6153, 20170, 20171]
    static let timeout: Duration = .milliseconds(300)

    private let systemProxy: @Sendable () -> ProxyEndpoint?
    private let probe: Prober

    public init() {
        self.init(systemProxy: { SystemProxyDetector.current() }, probe: { endpoint, timeout in
            await ProxyWatcher.probe(endpoint: endpoint, timeout: timeout)
        })
    }

    init(systemProxy: @escaping @Sendable () -> ProxyEndpoint?, probe: @escaping Prober) {
        self.systemProxy = systemProxy
        self.probe = probe
    }

    /// A configured system proxy is authoritative when enabling the watch. For a replacement hint it
    /// must also answer, and the failed watched endpoint must be excluded from all candidates.
    public func detect(excluding watched: ProxyEndpoint? = nil) async -> ProxyEndpoint? {
        if let system = systemProxy(), system != watched {
            if watched == nil { return system }
            if await probe(system, Self.timeout) { return system }
        }
        let probe = probe
        return await withTaskGroup(of: ProxyEndpoint?.self) { group in
            for port in Self.ports {
                let endpoint = ProxyEndpoint(host: "127.0.0.1", port: port)
                guard endpoint != watched else { continue }
                group.addTask {
                    await probe(endpoint, Self.timeout) ? endpoint : nil
                }
            }
            var listening: [ProxyEndpoint] = []
            for await endpoint in group {
                if let endpoint { listening.append(endpoint) }
            }
            return Self.preferred(in: listening)
        }
    }

    /// Pure selection: response speed must not decide which proxy the user is offered.
    static func preferred(in listening: [ProxyEndpoint]) -> ProxyEndpoint? {
        ports.lazy.map { ProxyEndpoint(host: "127.0.0.1", port: $0) }
            .first { listening.contains($0) }
    }

    static func alternative(
        watched: ProxyEndpoint?, isDown: Bool, detected: ProxyEndpoint?
    ) -> ProxyEndpoint? {
        guard isDown, let watched, let detected, watched != detected else { return nil }
        return detected
    }
}
