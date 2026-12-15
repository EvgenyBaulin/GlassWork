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

    /// Any system proxy, including automatic configuration: the country check then has to go the way
    /// apps go (through the proxy), so it cannot pin an IP family.
    static func anyConfigured() -> Bool {
        guard let proxies = SCDynamicStoreCopyProxies(nil) as? [String: Any] else { return false }
        let switches = [
            kSCPropNetProxiesSOCKSEnable, kSCPropNetProxiesHTTPSEnable, kSCPropNetProxiesHTTPEnable,
            kSCPropNetProxiesProxyAutoConfigEnable, kSCPropNetProxiesProxyAutoDiscoveryEnable,
        ]
        return switches.contains { (proxies[$0 as String] as? Int) == 1 }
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
