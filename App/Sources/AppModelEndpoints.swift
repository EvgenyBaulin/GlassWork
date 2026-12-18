import Foundation
import GlassWorkCore
import Network
import WidgetKit

/// Path availability is observed here so the endpoint store only needs a Boolean.
@MainActor
final class EndpointConnectivity {
    private let monitor = NWPathMonitor()
    private var lastAvailable: Bool?
    private let onChange: @MainActor (Bool) -> Void

    init(onChange: @escaping @MainActor (Bool) -> Void) {
        self.onChange = onChange
        monitor.pathUpdateHandler = { [weak self] path in
            let available = path.status == .satisfied
            Task { @MainActor in self?.report(available) }
        }
        monitor.start(queue: DispatchQueue(label: "GlassWork.endpoint-connectivity"))
    }

    deinit {
        monitor.cancel()
    }

    func stop() {
        monitor.cancel()
    }

    private func report(_ available: Bool) {
        guard available != lastAvailable else { return }
        lastAvailable = available
        onChange(available)
    }
}

extension AppModel {
    func endpointsConnectionChanged(_ available: Bool) {
        monitor.activity.setEndpointNetworkAvailable(available)
        Task {
            if available {
                await monitor.activity.check(store.settings.widgets.endpoints)
            }
            if writeWidgetSnapshot() {
                WidgetCenter.shared.reloadTimelines(ofKind: WidgetKind.endpoints.rawValue)
            }
        }
    }
}
