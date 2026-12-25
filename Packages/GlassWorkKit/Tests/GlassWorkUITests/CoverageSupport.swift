import AppKit
import Foundation
@testable import GlassWorkCore
@testable import GlassWorkUI
import SnapshotTesting
import SwiftUI
import Testing

/// Sound and capture as a quiet Mac reports them, so no picture follows this Mac's volume.
private final class QuietMedia: SystemMediaBackend {
    func read() -> SystemMediaReading {
        SystemMediaReading(sound: SoundInfo(outputName: "Speakers", volume: 0.62))
    }

    func startListening(_: @escaping @MainActor () -> Void) {}
    func stopListening() {}
}

/// Shared pieces of the suites that walk every module, screen and icon.
enum Coverage {
    /// 15 January 2027, 08:00 UTC: far from a month or year boundary in every time zone.
    static let now = Date(timeIntervalSince1970: 1_800_000_000)

    static let languages: [AppLanguage] = [.english, .russian]

    static func suffix(_ language: AppLanguage) -> String {
        language == .russian ? "ru" : "en"
    }

    static func locale(_ language: AppLanguage) -> Locale {
        Locale(identifier: language == .russian ? "ru_RU" : "en_US")
    }

    static var snapshotsAreOn: Bool {
        ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil
    }

    /// The package's test folder, for reading sources and committed snapshots.
    static let testsFolder = URL(filePath: #filePath).deletingLastPathComponent()
    static let repository = testsFolder.appending(path: "../../../..").standardized

    /// True when a committed snapshot exists in both appearances. `prefix` is `Suite/test.name`.
    static func hasSnapshots(_ prefix: String) -> Bool {
        let folder = testsFolder.appending(path: "__Snapshots__")
        return ["dark", "light"].allSatisfy { theme in
            FileManager.default.fileExists(atPath: folder.appending(path: "\(prefix)-\(theme).png").path)
        }
    }

    /// A monitor that reads and writes only throwaway folders, so no snapshot can show this Mac's own data.
    @MainActor
    static func monitor() -> SystemMonitor {
        let monitor = SystemMonitor(
            weather: WeatherStore(fetcher: NoNetwork(), store: SnapshotStore(directory: sampleFolder())),
            rates: RatesStore(fetcher: NoNetwork(), store: SnapshotStore(directory: sampleFolder())),
            clipboard: ClipboardStore(folder: sampleFolder()),
            shelf: ShelfStore(folder: sampleFolder()),
            media: SystemMediaStore(backend: QuietMedia()),
            personal: PersonalWidgetStore(images: SnapshotStore(directory: sampleFolder())),
            everyday: EverydayStore(store: SnapshotStore(directory: sampleFolder()))
        )
        monitor.deviceReader = { [] }
        return monitor
    }

    @MainActor
    static func settings() -> SettingsStore {
        SettingsStore(file: SettingsFile(url: sampleFolder().appending(path: "settings.json")))
    }

    @MainActor
    static func assertImage(
        _ view: NSView,
        name: String,
        testName: String,
        fileID: StaticString = #fileID,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let record = ProcessInfo.processInfo.environment["GW_RECORD_SNAPSHOTS"] != nil
        withSnapshotTesting(record: record ? .all : .missing) {
            assertSnapshot(
                of: view, as: .image(precision: 0.98), named: name,
                fileID: fileID, file: file, testName: testName, line: line
            )
        }
    }
}
