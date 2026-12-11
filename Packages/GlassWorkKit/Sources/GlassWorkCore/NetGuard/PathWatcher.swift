import Foundation
import NetGuardCore
import Network

/// Reports the default route on every path update, in order, on the main actor.
/// Restartable: each `start()` creates a fresh `NWPathMonitor` (a cancelled monitor cannot be restarted).
@MainActor
final class PathWatcher {
    /// The default route and the gateways of the path: a new Wi-Fi network on the same interface keeps
    /// the route but changes the gateways.
    var onChange: (DefaultRoute, [String]) -> Void = { _, _ in }

    private var monitor: NWPathMonitor?
    private let queue = DispatchQueue(label: "io.github.evgenybaulin.GlassWork.netguard.path")

    nonisolated static func route(for path: NWPath) -> DefaultRoute {
        guard path.status == .satisfied, let interface = path.availableInterfaces.first else {
            return DefaultRoute(interfaceName: nil, isTunnel: false)
        }
        return DefaultRoute(
            interfaceName: interface.name,
            isTunnel: interface.type == .other && interface.name.hasPrefix("utun")
        )
    }

    func start() {
        guard monitor == nil else { return }
        let monitor = NWPathMonitor()
        self.monitor = monitor
        monitor.pathUpdateHandler = { @Sendable [weak self, weak monitor] path in
            let route = PathWatcher.route(for: path)
            let gateways = path.gateways.map(\.debugDescription)
            // A serial queue hop keeps updates in order (a Task per update would not).
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    // Drop updates still queued from a monitor that was stopped meanwhile.
                    guard let self, let monitor, self.monitor === monitor else { return }
                    self.onChange(route, gateways)
                }
            }
        }
        monitor.start(queue: queue)
    }

    func stop() {
        monitor?.cancel()
        monitor = nil
    }
}
