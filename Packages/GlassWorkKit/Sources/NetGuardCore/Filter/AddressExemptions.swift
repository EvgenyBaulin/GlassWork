import Foundation
import Network

/// Addresses that are never blocked (spec 7.4): loopback, link-local, RFC 1918, multicast, IPv6 ULA,
/// and limited broadcast 255.255.255.255.
public enum AddressExemptions {
    public static func isExempt(address: String) -> Bool {
        var addressText = Substring(address)
        if let pct = addressText.firstIndex(of: "%") {
            addressText = addressText[..<pct]
        }
        let str = String(addressText)
        if let ipv4Address = IPv4Address(str) {
            return isExempt(ipv4Address: Array(ipv4Address.rawValue))
        }
        if let ipv6Address = IPv6Address(str) {
            let bytes = Array(ipv6Address.rawValue)
            guard bytes.count == 16 else { return false }
            // IPv4-mapped ::ffff:a.b.c.d is classified by the embedded IPv4.
            if bytes[0 ..< 10].allSatisfy({ $0 == 0 }), bytes[10] == 0xFF, bytes[11] == 0xFF {
                return isExempt(ipv4Address: Array(bytes[12 ..< 16]))
            }
            if bytes[0 ..< 15].allSatisfy({ $0 == 0 }), bytes[15] == 1 {
                return true
            } // ::1
            if bytes[0] == 0xFE, (bytes[1] & 0xC0) == 0x80 {
                return true
            } // fe80::/10
            if (bytes[0] & 0xFE) == 0xFC {
                return true
            } // fc00::/7 ULA
            if bytes[0] == 0xFF {
                return true
            } // ff00::/8
            return false
        }
        return false
    }

    private static func isExempt(ipv4Address bytes: [UInt8]) -> Bool {
        guard bytes.count == 4 else { return false }
        switch bytes[0] {
        case 127, 10: return true
        case 169: return bytes[1] == 254
        case 172: return bytes[1] >= 16 && bytes[1] <= 31
        case 192: return bytes[1] == 168
        case 224 ... 239: return true
        case 255: return bytes[1] == 255 && bytes[2] == 255 && bytes[3] == 255
        default: return false
        }
    }
}
