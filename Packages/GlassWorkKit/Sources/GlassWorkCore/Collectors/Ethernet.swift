import Foundation
import IOKit

public enum EthernetDuplex: String, Codable, Sendable {
    case full, half
}

public struct EthernetLink: Codable, Sendable, Equatable {
    public let interfaceName: String
    public let isActive: Bool
    /// Negotiated bits per second, never the adapter's advertised maximum.
    public let speed: Double?
    public let duplex: EthernetDuplex?

    public init(interfaceName: String, isActive: Bool, speed: Double?, duplex: EthernetDuplex?) {
        self.interfaceName = interfaceName
        self.isActive = isActive
        self.speed = isActive ? speed : nil
        self.duplex = isActive ? duplex : nil
    }
}

public struct EthernetReading: Codable, Sendable, Equatable {
    public let link: EthernetLink
    public let isPrimary: Bool

    public init(link: EthernetLink, isPrimary: Bool) {
        self.link = link
        self.isPrimary = isPrimary
    }
}

public enum EthernetParser {
    /// ifconfig's selected medium is in parentheses after autoselect; ignore the list of supported media.
    public static func link(_ output: ProcessOutput, interface: String) -> EthernetLink? {
        guard output.status == 0,
              output.stdout.hasPrefix("\(interface):"),
              let status = output.stdout.firstMatch(of: /(?m)^[ \t]*status:[ \t]*(active|inactive)[ \t]*$/)
        else { return nil }
        let active = status.1 == "active"
        let media = output.stdout.firstMatch(of: /(?m)^[ \t]*media:[ \t]*([^\r\n]*)/).map { String($0.1) } ?? ""
        let selected = media.firstMatch(of: /\(([^)]*)\)/).map { String($0.1) } ?? media
        let normalized = selected.lowercased()
        let match = normalized.firstMatch(of: /([0-9]+(?:\.[0-9]+)?)(g?)base[-a-z0-9]*/)
        let speed = match.flatMap { value -> Double? in
            guard let number = Double(value.1) else { return nil }
            return number * (value.2 == "g" ? 1_000_000_000 : 1_000_000)
        }
        let duplex: EthernetDuplex? = normalized.contains("full-duplex") ? .full
            : normalized.contains("half-duplex") ? .half : nil
        return EthernetLink(interfaceName: interface, isActive: active, speed: speed, duplex: duplex)
    }
}

/// The same small ring drives packet loss and the latency chart. Missing replies count as lost probes.
public struct GatewayProbeLog: Sendable {
    private var probes: History<Double?>

    public init(capacity: Int = 20) {
        probes = History(capacity: capacity)
    }

    public mutating func append(_ milliseconds: Double?, at date: Date) {
        probes.append(milliseconds, at: date)
    }

    public var latest: Double? { probes.latest?.value }
    public var count: Int { probes.count }
    public var loss: Double? {
        guard !probes.isEmpty else { return nil }
        return Double(probes.points.filter { $0.value == nil }.count) / Double(probes.count)
    }

    /// A timeout is a gap, rather than a misleading zero-ms reply.
    public var history: [History<Double>.Point] {
        probes.points.compactMap { point in
            point.value.map { History<Double>.Point(date: point.date, value: $0) }
        }
    }
}

/// Shared by the short-lived production collectors. Link notifications advance the inventory generation.
actor EthernetLinkCache {
    static let shared = EthernetLinkCache()
    private var generation: UInt64?
    private var links: [String: EthernetLink] = [:]

    func read(
        interface: String, generation: UInt64,
        load: @Sendable () async -> EthernetLink?
    ) async -> EthernetLink? {
        if self.generation != generation {
            links = [:]
            self.generation = generation
        }
        if let link = links[interface] { return link }
        let link = await load()
        // A notification may have invalidated the cache while the command was in flight.
        if self.generation == generation { links[interface] = link }
        return link
    }
}

public struct EthernetCollector: Sendable {
    private let linkCache: EthernetLinkCache
    private let runner: ProcessRunning
    private let inventory: @Sendable () -> PrimaryNetworkInventory
    private let speed: @Sendable (String) -> Double?

    public init(runner: ProcessRunning) {
        self.runner = runner
        linkCache = .shared
        inventory = { PrimaryNetworkReader.read() }
        speed = { Self.linkSpeed($0) }
    }

    init(
        runner: ProcessRunning,
        inventory: @escaping @Sendable () -> PrimaryNetworkInventory,
        speed: @escaping @Sendable (String) -> Double? = { _ in nil },
        linkCache: EthernetLinkCache = EthernetLinkCache()
    ) {
        self.runner = runner
        self.linkCache = linkCache
        self.inventory = inventory
        self.speed = speed
    }

    public func read() async -> EthernetReading? {
        let inventory = inventory()
        guard inventory.services.contains(where: { $0.kind == .ethernet && $0.isActive != false }) else {
            return nil
        }
        var candidates: [NetworkServiceInterface] = []
        var links: [String: EthernetLink] = [:]
        for var candidate in inventory.services {
            // Names come from the system store, but still pass the same command boundary as scoped ping.
            guard candidate.name.wholeMatch(of: /[a-zA-Z0-9]+/) != nil else { continue }
            if candidate.isActive == false {
                if candidate.kind == .ethernet {
                    links[candidate.name] = EthernetLink(
                        interfaceName: candidate.name, isActive: false, speed: nil, duplex: nil
                    )
                }
                candidates.append(candidate)
                continue
            }
            if candidate.kind == .ethernet || candidate.isActive == nil {
                let name = candidate.name
                let link = await linkCache.read(interface: name, generation: inventory.generation) {
                    let output = try? await runner.run("/sbin/ifconfig", arguments: [name], timeout: 3)
                    guard let link = output.flatMap({ EthernetParser.link($0, interface: name) }) else { return nil }
                    return EthernetLink(
                        interfaceName: name, isActive: link.isActive,
                        speed: link.isActive ? speed(name) ?? link.speed : nil, duplex: link.duplex
                    )
                }
                candidate.isActive = link?.isActive ?? candidate.isActive
                if candidate.kind == .ethernet, let active = candidate.isActive {
                    links[candidate.name] = EthernetLink(
                        interfaceName: candidate.name,
                        isActive: active,
                        speed: active ? link?.speed ?? speed(candidate.name) : nil,
                        duplex: link?.duplex
                    )
                }
            }
            candidates.append(candidate)
        }
        let primary = PrimaryNetworkParser.physical(primary: inventory.primary, services: candidates)
        let wired = candidates.first { $0.name == primary?.name && $0.kind == .ethernet }
            ?? candidates.first { $0.kind == .ethernet && links[$0.name]?.isActive == true }
        guard let wired, let link = links[wired.name] else { return nil }
        return EthernetReading(link: link, isPrimary: primary?.name == wired.name)
    }

    private static func linkSpeed(_ name: String) -> Double? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(
            kIOMainPortDefault, IOServiceMatching("IOEthernetInterface"), &iterator
        ) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            defer { IOObjectRelease(entry) }
            let bsd = IORegistryEntryCreateCFProperty(entry, "BSD Name" as CFString, nil, 0)?
                .takeRetainedValue() as? String
            guard bsd == name else { continue }
            // The negotiated speed may live on either the interface or its network controller parent.
            let value = IORegistryEntrySearchCFProperty(
                entry, kIOServicePlane, "IOLinkSpeed" as CFString, nil,
                IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents)
            ) as? NSNumber
            guard let speed = value?.doubleValue, speed.isFinite, speed > 0 else { return nil }
            return speed
        }
        return nil
    }
}
