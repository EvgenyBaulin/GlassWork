import Foundation

public enum ProxyEvent: Equatable, Sendable { case down, recovered }

public struct ProxyHealth: Sendable {
    private let failuresToTrip: Int
    private var consecutiveFailures = 0
    private var isDown = false

    public init(failuresToTrip: Int = 2) {
        self.failuresToTrip = failuresToTrip
    }

    public mutating func record(success: Bool) -> ProxyEvent? {
        if success {
            consecutiveFailures = 0
            if isDown {
                isDown = false; return .recovered
            }
            return nil
        }
        consecutiveFailures += 1
        if !isDown, consecutiveFailures >= failuresToTrip {
            isDown = true
            return .down
        }
        return nil
    }
}
