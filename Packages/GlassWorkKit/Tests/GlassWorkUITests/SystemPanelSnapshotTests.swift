import Foundation
@testable import GlassWorkCore
@testable import GlassWorkUI
import Testing

/// The Disk panel's volumes and the words under each of them. Plural forms come from the compiled string catalog,
/// which only a local build with the full Xcode toolchain makes, so these run where the snapshots do.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct DiskPanelTextTests {
    @Test func oneVolumeIsNotPlural() {
        #expect(loc("\(1) volumes") == "1 volume")
        #expect(loc("\(3) volumes") == "3 volumes")
    }

    @Test func uptimeIsWrittenOut() {
        #expect(UptimePanelContent.long(12 * 86400 + 4 * 3600) == "12 days 4 hours")
        #expect(UptimePanelContent.long(86400 + 3600) == "1 day 1 hour")
        #expect(UptimePanelContent.long(3 * 86400 + 59) == "3 days")
        #expect(UptimePanelContent.long(61) == "1 minute")
    }

    @Test func memoryUsesBinaryUnits() {
        #expect(MemoryText.bytes(32 << 30) == "32 GB")
        #expect(MemoryText.bytes(512 << 20) == "512 MB")
    }

    @Test func sizesKeepThreeDigits() {
        #expect(DiskText.size(214e9) == "214 GB")
        #expect(DiskText.size(1.21e12) == "1.21 TB")
        #expect(DiskText.size(2.1e9) == "2.1 GB")
        #expect(DiskText.size(18e9) == "18 GB")
        #expect(DiskText.size(2e12) == "2 TB")
        #expect(DiskText.rate(12e6) == "12 MB/s")
        #expect(DiskText.rate(0) == "0 B/s")
    }

    @Test func detailSaysWhatTheVolumeIs() {
        #expect(DiskText.detail(SystemPanelSamples.startup) == "APFS · startup disk · purgeable 18 GB counted as free")
        #expect(DiskText.detail(SystemPanelSamples.backup) == "External · APFS")
        #expect(DiskText.detail(SystemPanelSamples.image) == "Disk image · read-only")
    }
}

@MainActor
enum SystemPanelSamples {
    private static let gigabyte: UInt64 = 1_000_000_000

    static let startup = DiskVolume(
        name: "Macintosh HD", path: "/", total: 494 * gigabyte, free: 214 * gigabyte, isInternal: true,
        isEjectable: false, isDiskImage: false, isNetwork: false, format: "APFS", purgeable: 18 * gigabyte,
        isReadOnly: true
    )
    static let backup = DiskVolume(
        name: "Backup", path: "/Volumes/Backup", total: 2000 * gigabyte, free: 1210 * gigabyte, isInternal: false,
        isEjectable: true, isDiskImage: false, isNetwork: false, format: "APFS", purgeable: 0, isReadOnly: false
    )
    static let image = DiskVolume(
        name: "Xcode 26.dmg", path: "/Volumes/Xcode 26", total: 18 * gigabyte, free: 2_100_000_000, isInternal: false,
        isEjectable: true, isDiskImage: true, isNetwork: false, format: "APFS", purgeable: 0, isReadOnly: true
    )
}

/// The system panels drawn the way the design shows them.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct SystemPanelSnapshotTests {
    @Test(arguments: [false, true])
    func diskWithThreeVolumes(dark: Bool) {
        let view = DiskPanelContent(
            volumes: [SystemPanelSamples.startup, SystemPanelSamples.backup, SystemPanelSamples.image],
            activity: DiskActivity(read: 12e6, write: 3.1e6),
            points: { metric in
                samplePoints(count: 30, step: 2, base: metric == .diskRead ? 8e6 : 2e6, swing: 3e6)
            }
        )
        assertPanel(view, dark: dark, name: "disk")
    }

    @Test(arguments: [false, true])
    func diskWithOneVolume(dark: Bool) {
        let view = DiskPanelContent(
            volumes: [SystemPanelSamples.startup],
            activity: nil,
            points: { _ in [] }
        )
        assertPanel(view, dark: dark, name: "disk-one")
    }

    private static let gibibyte: UInt64 = 1 << 30

    private static var memory: MemorySample {
        MemorySample(
            total: 32 * gibibyte,
            app: 11200 * gibibyte / 1000,
            wired: 3900 * gibibyte / 1000,
            compressed: 2100 * gibibyte / 1000,
            cached: 2600 * gibibyte / 1000,
            free: 12 * gibibyte,
            swapUsed: 1200 * gibibyte / 1000,
            swapTotal: 2 * gibibyte,
            pressure: .normal
        )
    }

    @Test(arguments: [false, true])
    func memoryWithPressureAndBreakdown(dark: Bool) {
        let view = MemoryPanelContent(
            memory: Self.memory,
            apps: AppSamples.apps,
            points: samplePoints(count: 30, step: 2, base: 0.62, swing: 0.02)
        )
        assertPanel(view, dark: dark, name: "memory")
    }

    @Test(arguments: [false, true])
    func overviewWithRingsAndProcesses(dark: Bool) {
        let processes = [
            ProcessUsage(pid: 10, name: "Xcode", cpu: 18.2, memory: 3_100_000_000),
            ProcessUsage(pid: 11, name: "Safari", cpu: 6.4, memory: 1_800_000_000),
            ProcessUsage(pid: 12, name: "WindowServer", cpu: 4.1, memory: 600_000_000),
            ProcessUsage(pid: 13, name: "node", cpu: 3.7, memory: 1_200_000_000),
            ProcessUsage(pid: 14, name: "GlassWork", cpu: 0.6, memory: 48_000_000),
            ProcessUsage(pid: 15, name: "Finder", cpu: 0.2, memory: 90_000_000),
        ]
        let view = OverviewPanelContent(
            cpu: CPUSample(total: 0.23, user: 0.14, system: 0.09, idle: 0.77, cores: []),
            memory: Self.memory,
            disk: SystemPanelSamples.startup,
            processes: processes
        )
        assertPanel(view, dark: dark, name: "overview")
    }
}
