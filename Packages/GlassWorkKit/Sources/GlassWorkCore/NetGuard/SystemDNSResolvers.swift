import Foundation
import SystemConfiguration

/// Addresses of the DNS resolvers macOS is configured to use: the global list and the per-service lists
/// (VPN split DNS included). The filter exempts DNS only to these.
enum SystemDNSResolvers {
    static func current() -> [String] {
        guard let store = SCDynamicStoreCreate(nil, "GlassWork" as CFString, nil, nil) else { return [] }
        var keys = ["State:/Network/Global/DNS"]
        if let services = SCDynamicStoreCopyKeyList(store, "State:/Network/Service/.*/DNS" as CFString) as? [String] {
            keys += services.sorted()
        }
        var seen = Set<String>()
        var out: [String] = []
        for key in keys {
            guard let value = SCDynamicStoreCopyValue(store, key as CFString) as? [String: Any],
                  let servers = value[kSCPropNetDNSServerAddresses as String] as? [String]
            else { continue }
            for server in servers where seen.insert(server).inserted {
                out.append(server)
            }
        }
        return out
    }
}
