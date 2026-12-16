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

enum PrimaryNetworkReader {
    static func read() -> PrimaryNetworkInventory {
        guard let store = SCDynamicStoreCreate(nil, "GlassWork" as CFString, nil, nil) else {
            return PrimaryNetworkInventory(primary: nil, services: [])
        }
        let state = dictionary(store, "State:/Network/Global/IPv4")
        let setup = dictionary(store, "Setup:/Network/Global/IPv4")
        let primary = state["PrimaryInterface"] as? String
        guard let preferences = SCPreferencesCreate(nil, "GlassWork" as CFString, nil),
              let set = SCNetworkSetCopyCurrent(preferences),
              let services = SCNetworkSetCopyServices(set) as? [SCNetworkService]
        else { return PrimaryNetworkInventory(primary: primary, services: []) }
        let order = PrimaryNetworkParser.serviceOrder(
            state: state["ServiceOrder"] as? [String], setup: setup["ServiceOrder"] as? [String],
            configured: SCNetworkSetGetServiceOrder(set) as? [String]
        )
        let ranked = services.sorted { left, right in
            let lhs = SCNetworkServiceGetServiceID(left) as String? ?? ""
            let rhs = SCNetworkServiceGetServiceID(right) as String? ?? ""
            return (order.firstIndex(of: lhs) ?? Int.max) < (order.firstIndex(of: rhs) ?? Int.max)
        }
        var seen = Set<String>()
        let interfaces = ranked.compactMap { service -> NetworkServiceInterface? in
            guard SCNetworkServiceGetEnabled(service),
                  let id = SCNetworkServiceGetServiceID(service) as String?,
                  let interface = SCNetworkServiceGetInterface(service),
                  let name = SCNetworkInterfaceGetBSDName(interface) as String?,
                  seen.insert(name).inserted
            else { return nil }
            let type = SCNetworkInterfaceGetInterfaceType(interface) as String?
            let link = dictionary(store, "State:/Network/Interface/\(name)/Link")
            let ipv4 = dictionary(store, "State:/Network/Service/\(id)/IPv4")
            return NetworkServiceInterface(
                name: name, kind: PrimaryNetworkParser.kind(type),
                isActive: link["Active"] as? Bool,
                hasIPv4: !(ipv4["Addresses"] as? [String] ?? []).isEmpty
            )
        }
        return PrimaryNetworkInventory(primary: primary, services: interfaces)
    }

    private static func dictionary(_ store: SCDynamicStore, _ key: String) -> [String: Any] {
        SCDynamicStoreCopyValue(store, key as CFString) as? [String: Any] ?? [:]
    }
}
