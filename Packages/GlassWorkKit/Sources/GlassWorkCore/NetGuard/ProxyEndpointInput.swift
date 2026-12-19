import Foundation
import NetGuardCore
import Network

public extension ProxyEndpoint {
    /// A host name or IP literal and a decimal TCP port, without a scheme, path or credentials.
    static func validated(host: String, port: String) -> ProxyEndpoint? {
        let host = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty, let number = Int(port), (1 ... 65535).contains(number),
              !port.isEmpty, port.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        if IPv4Address(host) == nil, IPv6Address(host) == nil {
            let labels = host.split(separator: ".", omittingEmptySubsequences: false)
            guard host.count <= 253, labels.allSatisfy({ label in
                !label.isEmpty && label.count <= 63 && label.first != "-" && label.last != "-"
                    && label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
            }) else { return nil }
        }
        return ProxyEndpoint(host: host, port: number)
    }

    var displayAddress: String {
        host.contains(":") ? "[\(host)]:\(port)" : "\(host):\(port)"
    }
}
