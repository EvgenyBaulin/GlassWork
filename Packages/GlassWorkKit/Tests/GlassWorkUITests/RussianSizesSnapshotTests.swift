import Foundation
@testable import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

/// Sizes in Russian where they are read most: the clipboard, the shelf and the list of apps.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct RussianSizesSnapshotTests {
    @Test(arguments: [true, false])
    func clipboardPicture(dark: Bool) {
        let store = ClipboardStore(folder: sampleFolder())
        var settings = ClipboardSettings()
        settings.isRecording = true
        store.apply(settings)
        var picture = ClipboardEntry(
            kind: .image, text: "", byteCount: 1_200_000, appName: "Screenshot",
            date: sampleNow.addingTimeInterval(-360), fingerprint: "picture"
        )
        picture.pixelWidth = 1440
        picture.pixelHeight = 900
        store.add(ClipboardCapture(entry: picture))
        AppLocalization.$override.withValue(.russian) {
            let view = ClipboardSection(store: store, now: sampleNow, selection: store.history.entries.first?.id)
                .frame(width: 680, height: 420, alignment: .top)
                .environment(\.locale, Locale(identifier: "ru_RU"))
                .environment(\.timeZone, .gmt)
            snapshotPanel(view, name: "clipboard", dark: dark)
        }
    }

    @Test(arguments: [true, false])
    func shelfTotal(dark: Bool) async throws {
        let store = ShelfStore(folder: sampleFolder())
        var settings = ShelfSettings()
        settings.showsThumbnails = false
        store.apply(settings)
        let folder = sampleFolder()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "build-1.4.zip", directoryHint: .notDirectory)
        try Data(repeating: 0, count: 4_200_000).write(to: url)
        await store.add([url], at: Date(timeIntervalSince1970: 1_800_000_000))
        AppLocalization.$override.withValue(.russian) {
            assertPanel(ShelfPanel(store: store), dark: dark, name: "shelf-ru")
        }
    }

    @Test(arguments: [true, false])
    func appsMemory(dark: Bool) {
        AppLocalization.$override.withValue(.russian) {
            let view = AppsSection(monitor: AppSamples.monitor(), now: AppSamples.now, sort: .memory) { _ in }
                .frame(width: 680, height: 596)
            snapshotPanel(view, name: "apps", dark: dark)
        }
    }
}
