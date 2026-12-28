import Foundation
import SystemConfiguration

enum NetworkInterfaceKind: String, Sendable {
    case ethernet, wifi, other
}

/// Plain inputs keep interface choice independent of SystemConfiguration and easy to test.
struct NetworkServiceInterface: Sendable, Equatable {
    let name: String
    let kind: NetworkInterfaceKind
    var isActive: Bool?
    let hasIPv4: Bool
}

struct PrimaryNetworkInventory: Sendable {
    let primary: String?
    let services: [NetworkServiceInterface]
    var generation: UInt64 = 0
}

enum PrimaryNetworkParser {
    static func kind(_ hardware: String?) -> NetworkInterfaceKind {
        switch hardware {
        case "Ethernet": .ethernet
        case "IEEE80211", "AirPort", "Wi-Fi": .wifi
        default: .other
        }
    }

    static func serviceOrder(state: [String]?, setup: [String]?, configured: [String]?) -> [String] {
        [state, setup, configured].compactMap(\.self).first { !$0.isEmpty } ?? []
    }

    static func isTunnel(_ name: String) -> Bool {
        ["utun", "ipsec", "ppp", "tun", "tap"].contains(where: name.hasPrefix)
    }

    static func physical(primary: String?, services: [NetworkServiceInterface]) -> NetworkServiceInterface? {
        guard let primary else { return nil }
        if !isTunnel(primary) {
            return services.first { $0.name == primary }
        }
        // A VPN owns the default route, so it cannot identify the physical carrier. Use the first
        // active IPv4 service in the system's service order beneath the tunnel instead. This follows
        // macOS service preference; it is an inference when a VPN routes over several physical links.
        return services.first {
            !isTunnel($0.name) && $0.kind != .other && $0.isActive == true && $0.hasIPv4
        }
    }
}

/// Serializes lazy loads and invalidation, including notifications arriving during a read.
final class NetworkConfigurationCache<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Value?
    private var generation: UInt64 = 0

    func invalidate() {
        lock.lock()
        defer { lock.unlock() }
        value = nil
        generation &+= 1
    }

    func read(load: () -> Value) -> (value: Value, generation: UInt64) {
        lock.lock()
        defer { lock.unlock() }
        if let value { return (value, generation) }
        let loaded = load()
        value = loaded
        return (loaded, generation)
    }
}

private struct ConfiguredNetworkService: Sendable {
    let id: String
    let name: String
    let kind: NetworkInterfaceKind
}

private struct ConfiguredNetworkServices: Sendable {
    let services: [ConfiguredNetworkService]
    let order: [String]?
}

enum PrimaryNetworkReader {
    private static let cache = NetworkConfigurationCache<ConfiguredNetworkServices>()
    /// Retain the notification session for the lifetime of the cache. Only plain Sendable values are cached.
    private static let notifications = NetworkConfigurationNotifications()

    static func read() -> PrimaryNetworkInventory {
        guard let store = SCDynamicStoreCreate(nil, "GlassWork" as CFString, nil, nil) else {
            return PrimaryNetworkInventory(primary: nil, services: [])
        }
        let watching = notifications.isWatching
        // If notification registration failed, prefer fresh data over a permanently stale cache.
        if !watching { cache.invalidate() }
        let cached = cache.read(load: configuredServices)
        let state = dictionary(store, "State:/Network/Global/IPv4")
        let setup = dictionary(store, "Setup:/Network/Global/IPv4")
        let order = PrimaryNetworkParser.serviceOrder(
            state: state["ServiceOrder"] as? [String], setup: setup["ServiceOrder"] as? [String],
            configured: cached.value.order
        )
        let ranked = cached.value.services.sorted {
            (order.firstIndex(of: $0.id) ?? Int.max) < (order.firstIndex(of: $1.id) ?? Int.max)
        }
        var seen = Set<String>()
        let interfaces = ranked.compactMap { service -> NetworkServiceInterface? in
            guard seen.insert(service.name).inserted else { return nil }
            let link = dictionary(store, "State:/Network/Interface/\(service.name)/Link")
            let ipv4 = dictionary(store, "State:/Network/Service/\(service.id)/IPv4")
            return NetworkServiceInterface(
                name: service.name, kind: service.kind, isActive: link["Active"] as? Bool,
                hasIPv4: !(ipv4["Addresses"] as? [String] ?? []).isEmpty
            )
        }
        return PrimaryNetworkInventory(
            primary: state["PrimaryInterface"] as? String, services: interfaces, generation: cached.generation
        )
    }

    private static func configuredServices() -> ConfiguredNetworkServices {
        guard let preferences = SCPreferencesCreate(nil, "GlassWork" as CFString, nil),
              let set = SCNetworkSetCopyCurrent(preferences),
              let services = SCNetworkSetCopyServices(set) as? [SCNetworkService]
        else { return ConfiguredNetworkServices(services: [], order: nil) }
        let configured = services.compactMap { service -> ConfiguredNetworkService? in
            guard SCNetworkServiceGetEnabled(service),
                  let id = SCNetworkServiceGetServiceID(service) as String?,
                  let interface = SCNetworkServiceGetInterface(service),
                  let name = SCNetworkInterfaceGetBSDName(interface) as String?
            else { return nil }
            return ConfiguredNetworkService(
                id: id, name: name,
                kind: PrimaryNetworkParser.kind(SCNetworkInterfaceGetInterfaceType(interface) as String?)
            )
        }
        return ConfiguredNetworkServices(services: configured, order: SCNetworkSetGetServiceOrder(set) as? [String])
    }

    private static func dictionary(_ store: SCDynamicStore, _ key: String) -> [String: Any] {
        SCDynamicStoreCopyValue(store, key as CFString) as? [String: Any] ?? [:]
    }
}

/// The session is immutable after initialization; callbacks touch only the locked cache.
private final class NetworkConfigurationNotifications: @unchecked Sendable {
    private let store: SCDynamicStore?
    let isWatching: Bool

    init() {
        store = SCDynamicStoreCreate(nil, "GlassWork.network-configuration" as CFString, { _, _, _ in
            PrimaryNetworkReader.invalidateConfiguration()
        }, nil)
        if let store {
            let patterns = [
                "Setup:/Network/.*", "State:/Network/Global/IPv4",
                "State:/Network/Interface/.*/Link", "State:/Network/Service/.*/IPv4",
            ] as CFArray
            isWatching = SCDynamicStoreSetNotificationKeys(store, nil, patterns)
                && SCDynamicStoreSetDispatchQueue(store, DispatchQueue(label: "GlassWork.network-configuration"))
        } else {
            isWatching = false
        }
    }
}

private extension PrimaryNetworkReader {
    static func invalidateConfiguration() { cache.invalidate() }
}
