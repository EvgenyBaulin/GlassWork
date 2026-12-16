import AppKit
@testable import GlassWorkCore
@testable import GlassWorkUI
import SnapshotTesting
import SwiftUI
import Testing

/// Top Apps with both rankings and Storage with disk details, large sizes, in both appearances.
/// Pixel snapshots run locally only.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct SystemWidgetGapsSnapshotTests {
    private func render(_ kind: WidgetKind, _ snapshot: WidgetSnapshot, name: String, sizes: [WidgetSize]) {
        for size in sizes {
            for dark in [true, false] {
                widgetSnapshot(
                    WidgetFace(kind: kind, size: size, snapshot: snapshot, now: sampleNow),
                    size: size,
                    dark: dark,
                    named: "\(name)-\(size.rawValue)-\(dark ? "dark" : "light")"
                )
            }
        }
    }

    private var topApps: WidgetSnapshot {
        let names = ["Xcode", "Safari", "Figma", "Slack", "Music", "Terminal", "Mail", "Finder", "Telegram"]
        let cpu = [7.8, 4.1, 3.2, 2.0, 1.4, 1.1, 0.8, 0.6, 0.2]
        let memory: [UInt64] = [2400, 1600, 1100, 800, 400, 200, 300, 100, 500].map { $0 * 1_000_000 }
        var snapshot = WidgetSnapshot(date: sampleNow)
        snapshot.apps = names.indices.map {
            ProcessUsage(pid: Int32($0 + 1), name: names[$0], cpu: cpu[$0], memory: memory[$0])
        }
        snapshot.cpu = CPUSample(total: 0.23, user: 0.15, system: 0.08, idle: 0.77, cores: [])
        snapshot.memory = MemorySample(
            total: 16_000_000_000, app: 8_000_000_000, wired: 1_400_000_000, compressed: 500_000_000,
            cached: 0, free: 0, swapUsed: 0, swapTotal: 0, pressure: .normal
        )
        return snapshot
    }

    @Test func topAppsLargeAndExtraLarge() {
        var snapshot = topApps
        snapshot.topAppsOptions = TopAppsOptions(ranking: .cpu)
        render(.topApps, snapshot, name: "top-apps-cpu", sizes: [.large, .extraLarge])
        snapshot.topAppsOptions = TopAppsOptions(ranking: .memory)
        render(.topApps, snapshot, name: "top-apps-memory", sizes: [.large])
    }

    @Test func storageLargeAndExtraLarge() {
        var snapshot = WidgetSnapshot(date: sampleNow)
        snapshot.volumes = [
            DiskVolume(
                name: "Macintosh HD", path: "/", total: 494_000_000_000, free: 182_000_000_000, isInternal: true,
                isEjectable: false, format: "APFS", purgeable: 14_000_000_000
            ),
            DiskVolume(
                name: "Backup", path: "/Volumes/Backup", total: 2_000_000_000_000, free: 1_210_000_000_000,
                isInternal: false, isEjectable: true, format: "APFS", connection: "USB"
            ),
            DiskVolume(
                name: "Archive", path: "/Volumes/Archive", total: 256_000_000_000, free: 64_000_000_000,
                isInternal: false, isEjectable: true, format: "ExFAT", connection: "USB"
            ),
            DiskVolume(
                name: "Installer.dmg", path: "/Volumes/Installer", total: 3_100_000_000, free: 0,
                isInternal: false, isEjectable: true, isDiskImage: true, isReadOnly: true
            ),
        ]
        render(.storage, snapshot, name: "storage", sizes: [.large, .extraLarge])
    }
}

struct SystemWidgetGapsTests {
    @Test func theRankingChoiceSurvivesTheIntentRoundTrip() {
        let action = WidgetCommand.Action.setTopAppsRanking(.memory)
        #expect(WidgetCommand.Action(encoded: action.encoded) == action)
        #expect(action.affectedKinds == [.topApps])
    }

    @Test func theChoiceIsWrittenWhereSettingsReadsIt() {
        var options: [String: String] = [:]
        TopAppsOptions.set(.memory, in: &options)
        #expect(TopAppsOptions(options: options).ranking == .memory)
    }

    /// An app that is quiet on the CPU but large must still make the memory list.
    @Test func memoryRanksFromItsOwnList() {
        var snapshot = WidgetSnapshot(date: Date(timeIntervalSince1970: 0))
        snapshot.apps = [ProcessUsage(pid: 1, name: "Busy", cpu: 50, memory: 100)]
        snapshot.memoryApps = [
            ProcessUsage(pid: 2, name: "Large", cpu: 0, memory: 9000),
            ProcessUsage(pid: 1, name: "Busy", cpu: 50, memory: 100),
        ]
        let ranked = TopAppsOptions(ranking: .memory).ranked(snapshot, limit: 5)
        #expect(ranked.map(\.name) == ["Large", "Busy"])
    }

    @Test func anOlderSnapshotWithoutTheNewFieldsStillDecodes() throws {
        let volume = DiskVolume(
            name: "Disk", path: "/", total: 10, free: 5, isInternal: true, isEjectable: false
        )
        var json = try #require(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(volume)) as? [String: Any]
        )
        for key in ["format", "connection", "purgeable", "isReadOnly"] {
            json[key] = nil
        }
        let decoded = try JSONDecoder().decode(DiskVolume.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(decoded.format == nil && decoded.purgeable == nil)
    }
}
