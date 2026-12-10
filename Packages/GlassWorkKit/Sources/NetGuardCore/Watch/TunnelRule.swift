import Foundation

public struct DefaultRoute: Equatable, Sendable {
    public let interfaceName: String?
    public let isTunnel: Bool

    public init(interfaceName: String?, isTunnel: Bool) {
        self.interfaceName = interfaceName
        self.isTunnel = isTunnel
    }
}

public enum TunnelRule {
    /// Lost only when the baseline route was a tunnel and the current route uses a different interface.
    public static func isLost(baseline: DefaultRoute?, current: DefaultRoute) -> Bool {
        guard let baseline, baseline.isTunnel else { return false }
        return current.interfaceName != baseline.interfaceName
    }
}
