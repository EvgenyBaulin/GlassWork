import Darwin
import Foundation
import SystemConfiguration

/// Cumulative byte counters of one interface.
public struct InterfaceCounters: Sendable, Equatable {
    public var name: String
    public var received: UInt64
    public var sent: UInt64
    public var isActive: Bool

    public init(name: String, received: UInt64, sent: UInt64, isActive: Bool = true) {
        self.name = name
        self.received = received
        self.sent = sent
        self.isActive = isActive
    }
}

public struct NetworkSample: Codable, Sendable, Equatable {
    public struct Interface: Codable, Sendable, Equatable {
        public var name: String
        public var download: Double
        public var upload: Double
    }

    /// Bytes per second.
    public var download: Double
    public var upload: Double
    /// Active physical interfaces, including ones with no traffic during this interval.
    public var interfaces: [Interface]
    public var sessionReceived: UInt64
    public var sessionSent: UInt64

    /// No active interface means no route out, which is not the same as an idle connection.
    public var isOffline: Bool {
        interfaces.isEmpty
    }

    /// Physical interfaces only: tunnels and virtual links would count the same traffic twice.
    public static func isPhysical(_ name: String) -> Bool {
        name.hasPrefix("en")
    }

    public static func between(
        _ previous: [InterfaceCounters],
        _ current: [InterfaceCounters],
        seconds: TimeInterval,
        sessionReceived: UInt64 = 0,
        sessionSent: UInt64 = 0
    ) -> NetworkSample {
        // The kernel lists each interface once, but a crash is too high a price if it ever does not.
        let old = Dictionary(previous.map { ($0.name, $0) }, uniquingKeysWith: { _, last in last })
        var interfaces: [Interface] = []
        var received: UInt64 = 0
        var sent: UInt64 = 0
        for counters in current where isPhysical(counters.name) && counters.isActive {
            let before = old[counters.name].flatMap { $0.isActive ? $0 : nil } ?? counters
            // Counters restart when an interface comes back up; that interval reads as zero.
            let inBytes = counters.received >= before.received ? counters.received - before.received : 0
            let outBytes = counters.sent >= before.sent ? counters.sent - before.sent : 0
            received += inBytes
            sent += outBytes
            interfaces.append(Interface(
                name: counters.name,
                download: Double(inBytes) / max(seconds, 0.001),
                upload: Double(outBytes) / max(seconds, 0.001)
            ))
        }
        return NetworkSample(
            download: Double(received) / max(seconds, 0.001),
            upload: Double(sent) / max(seconds, 0.001),
            interfaces: interfaces,
            sessionReceived: sessionReceived + received,
            sessionSent: sessionSent + sent
        )
    }
}

public extension NetworkSample {
    /// Speeds of one interface. Nil keeps the sum of all of them, and the session totals always cover them all.
    func only(_ name: String?) -> NetworkSample {
        guard let name else { return self }
        let match = interfaces.first { $0.name == name }
        var sample = self
        sample.download = match?.download ?? 0
        sample.upload = match?.upload ?? 0
        sample.interfaces = match.map { [$0] } ?? []
        return sample
    }
}

/// A physical interface and what macOS calls it.
public struct NetworkInterfaceInfo: Sendable, Equatable {
    public var name: String
    public var title: String

    public init(name: String, title: String) {
        self.name = name
        self.title = title
    }
}

public enum NetworkReader {
    /// Every physical interface, in the order macOS lists them.
    public static func interfaces() -> [NetworkInterfaceInfo] {
        let all = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] ?? []
        return all.compactMap { interface in
            guard let name = SCNetworkInterfaceGetBSDName(interface) as String?,
                  NetworkSample.isPhysical(name)
            else { return nil }
            let title = SCNetworkInterfaceGetLocalizedDisplayName(interface) as String?
            return NetworkInterfaceInfo(name: name, title: title.map { "\($0) · \(name)" } ?? name)
        }
    }

    /// IPv4 address of the first active physical interface, or of the one called `name`.
    public static func localAddress(of name: String? = nil) -> String? {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return nil }
        defer { freeifaddrs(head) }
        for entry in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let interface = entry.pointee
            guard let address = interface.ifa_addr, address.pointee.sa_family == UInt8(AF_INET),
                  NetworkSample.isPhysical(String(cString: interface.ifa_name)),
                  name == nil || String(cString: interface.ifa_name) == name,
                  interface.ifa_flags & UInt32(IFF_UP) != 0
            else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            let status = getnameinfo(
                address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST
            )
            if status == 0 {
                return String(cString: host)
            }
        }
        return nil
    }

    /// Asks an echo service for the public address. Only runs after the user turns it on.
    public static func publicAddress() async -> String? {
        guard let url = URL(string: "https://api.ipify.org"),
              let (data, _) = try? await URLSession.shared.data(from: url)
        else { return nil }
        return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 64-bit counters from the routing table: `getifaddrs` wraps at 4 GB.
    public static func counters() -> [InterfaceCounters] {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var length = 0
        guard sysctl(&mib, 6, nil, &length, nil, 0) == 0, length > 0 else { return [] }
        var buffer = [UInt8](repeating: 0, count: length)
        guard sysctl(&mib, 6, &buffer, &length, nil, 0) == 0 else { return [] }

        let links = SCDynamicStoreCopyMultiple(nil, nil, ["State:/Network/Interface/.*/Link"] as CFArray)
            as? [String: [String: Any]] ?? [:]
        var result: [InterfaceCounters] = []
        buffer.withUnsafeBytes { raw in
            var offset = 0
            while offset + MemoryLayout<if_msghdr>.size <= length {
                let header = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
                defer { offset += Int(header.ifm_msglen) }
                guard header.ifm_msglen > 0, Int32(header.ifm_type) == RTM_IFINFO2 else { continue }
                let message = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                var name = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
                guard if_indextoname(UInt32(message.ifm_index), &name) != nil else { continue }
                let interfaceName = String(cString: name)
                let linkActive =
                    links["State:/Network/Interface/\(interfaceName)/Link"]?[kSCPropNetLinkActive as String]
                        as? Bool
                result.append(InterfaceCounters(
                    name: interfaceName,
                    received: message.ifm_data.ifi_ibytes,
                    sent: message.ifm_data.ifi_obytes,
                    isActive: isActive(flags: message.ifm_flags, linkActive: linkActive)
                ))
            }
        }
        return result
    }

    /// A disconnected Wi-Fi interface may still have resources allocated (`IFF_RUNNING`).
    static func isActive(flags: Int32, linkActive: Bool?) -> Bool {
        flags & (IFF_UP | IFF_RUNNING) == (IFF_UP | IFF_RUNNING) && linkActive != false
    }
}
