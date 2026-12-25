import DiskArbitration
import Foundation

public struct DiskVolume: Codable, Sendable, Equatable, Identifiable {
    public var id: String {
        path
    }

    public var hardwareID: String?
    public var selectionID: String { hardwareID ?? path }

    public var name: String
    public var path: String
    public var total: UInt64
    public var free: UInt64
    public var isInternal: Bool
    public var isEjectable: Bool
    /// Optional, so a widget snapshot written before these existed still reads.
    public var isDiskImage: Bool?
    public var isNetwork: Bool?
    /// File system, like "APFS". Optional, so a snapshot written before these existed still reads.
    public var format: String?
    /// How the disk is attached, like "USB" or "Thunderbolt". Nil for the internal disk and network shares.
    public var connection: String?
    /// Space the system can free on demand: counted as free by `free`, but not by plain available capacity.
    public var purgeable: UInt64?
    public var isReadOnly: Bool?

    public var freeShare: Double {
        total > 0 ? Double(free) / Double(total) : 0
    }
}

public struct DiskCounters: Sendable, Equatable {
    public var read: UInt64
    public var written: UInt64

    public init(read: UInt64, written: UInt64) {
        self.read = read
        self.written = written
    }
}

public struct DiskActivity: Codable, Sendable, Equatable {
    /// Bytes per second.
    public var read: Double
    public var write: Double

    public static func between(
        _ previous: DiskCounters,
        _ current: DiskCounters,
        seconds: TimeInterval
    ) -> DiskActivity {
        let elapsed = max(seconds, 0.001)
        return DiskActivity(
            read: Double(current.read >= previous.read ? current.read - previous.read : 0) / elapsed,
            write: Double(current.written >= previous.written ? current.written - previous.written : 0) / elapsed
        )
    }
}

public enum DiskReader {
    private static let keys: [URLResourceKey] = [
        .volumeUUIDStringKey, .volumeNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey,
        .volumeIsInternalKey, .volumeIsEjectableKey, .volumeIsBrowsableKey, .volumeIsLocalKey,
        .volumeLocalizedFormatDescriptionKey, .volumeAvailableCapacityKey, .volumeIsReadOnlyKey,
    ]

    /// Mounted volumes, the startup disk first. Free space is counted the way Finder counts it.
    public static func volumes() -> [DiskVolume] {
        let urls = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: keys,
            options: [.skipHiddenVolumes]
        ) ?? []
        return urls.compactMap(volume).sorted { lhs, rhs in
            if (lhs.path == "/") != (rhs.path == "/") {
                return lhs.path == "/"
            }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    private static func volume(at url: URL) -> DiskVolume? {
        guard let values = try? url.resourceValues(forKeys: Set(keys)),
              values.volumeIsBrowsable == true,
              let total = values.volumeTotalCapacity
        else { return nil }
        let important = max(values.volumeAvailableCapacityForImportantUsage ?? 0, 0)
        let plain = max(values.volumeAvailableCapacity.map(Int64.init) ?? important, 0)
        let description = values.volumeIsLocal == false ? nil : diskDescription(url)
        return DiskVolume(
            hardwareID: values.volumeUUIDString,
            name: values.volumeName ?? url.lastPathComponent,
            path: url.path(percentEncoded: false),
            total: UInt64(total),
            free: UInt64(important),
            isInternal: values.volumeIsInternal ?? false,
            isEjectable: values.volumeIsEjectable ?? false,
            isDiskImage: values.volumeIsEjectable == true ? isDiskImage(description) : false,
            isNetwork: values.volumeIsLocal == false,
            format: values.volumeLocalizedFormatDescription,
            connection: connection(description),
            purgeable: UInt64(max(important - plain, 0)),
            isReadOnly: values.volumeIsReadOnly
        )
    }

    private static func diskDescription(_ url: URL) -> [String: Any]? {
        guard let session = DASessionCreate(kCFAllocatorDefault),
              let disk = DADiskCreateFromVolumePath(kCFAllocatorDefault, session, url as CFURL)
        else { return nil }
        return DADiskCopyDescription(disk) as? [String: Any]
    }

    /// Only the disk's description is read, nothing on the volume itself.
    private static func isDiskImage(_ description: [String: Any]?) -> Bool {
        description?[kDADiskDescriptionDeviceModelKey as String] as? String == "Disk Image"
    }

    /// The bus an external disk hangs on. The startup disk and disk images have none worth naming.
    static func connection(_ description: [String: Any]?) -> String? {
        guard let protocolName = description?[kDADiskDescriptionDeviceProtocolKey as String] as? String,
              protocolName != "Virtual Interface"
        else { return nil }
        return protocolName == "USB" || protocolName == "Thunderbolt" || protocolName == "SATA" ? protocolName : nil
    }

    public static func counters() -> DiskCounters {
        var total = DiskCounters(read: 0, written: 0)
        for properties in IORegistry.properties(ofClass: "IOBlockStorageDriver") {
            guard let statistics = properties["Statistics"] as? [String: Any] else { continue }
            total.read += (statistics["Bytes (Read)"] as? NSNumber)?.uint64Value ?? 0
            total.written += (statistics["Bytes (Write)"] as? NSNumber)?.uint64Value ?? 0
        }
        return total
    }
}
