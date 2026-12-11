import Foundation
import NetGuardCore
import SystemConfiguration

/// The first enabled system proxy (SOCKS, then HTTPS, then HTTP), offered as the endpoint to watch.
enum SystemProxyDetector {
    private struct Keys {
        let enable: CFString
        let host: CFString
        let port: CFString
    }

    static func current() -> ProxyEndpoint? {
        guard let proxies = SCDynamicStoreCopyProxies(nil) as? [String: Any] else { return nil }
        let candidates = [
            Keys(
                enable: kSCPropNetProxiesSOCKSEnable,
                host: kSCPropNetProxiesSOCKSProxy,
                port: kSCPropNetProxiesSOCKSPort
            ),
            Keys(
                enable: kSCPropNetProxiesHTTPSEnable,
                host: kSCPropNetProxiesHTTPSProxy,
                port: kSCPropNetProxiesHTTPSPort
            ),
            Keys(
                enable: kSCPropNetProxiesHTTPEnable,
                host: kSCPropNetProxiesHTTPProxy,
                port: kSCPropNetProxiesHTTPPort
            ),
        ]
        for candidate in candidates {
            guard (proxies[candidate.enable as String] as? Int) == 1,
                  let host = proxies[candidate.host as String] as? String, !host.isEmpty,
                  let port = proxies[candidate.port as String] as? Int, port > 0
            else { continue }
            return ProxyEndpoint(host: host, port: port)
        }
        return nil
    }
}
