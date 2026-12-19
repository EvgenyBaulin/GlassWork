import AppKit
@testable import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct KeyboardNavigationSnapshotTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test(arguments: [false, true])
    func clipboardSelectedRow(dark: Bool) {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ClipboardStore(folder: folder)
        var settings = ClipboardSettings()
        settings.isRecording = true
        store.apply(settings)
        for (index, text) in ["Release checklist", "https://example.com/design", "Meeting at 15:00"].enumerated() {
            let entry = ClipboardEntry(
                kind: index == 1 ? .link : .text,
                text: text,
                byteCount: text.utf8.count,
                appName: "Notes",
                date: now.addingTimeInterval(-Double(index + 1) * 60),
                fingerprint: text
            )
            store.add(ClipboardCapture(entry: entry))
        }
        let view = ClipboardPanel(store: store, now: now)
            .environment(\.keyboardInitialIndex, 1)
            .environment(\.locale, Locale(identifier: "en_US"))
        snapshotPanel(view, name: "clipboard-selected", dark: dark)
    }

    @Test(arguments: [false, true])
    func moduleSelectedRow(dark: Bool) {
        let view = DeviceBatteriesPanelContent(
            devices: [
                DeviceBattery(name: "Magic Mouse", kind: .mouse, charge: 0.45),
                DeviceBattery(name: "AirPods Pro", kind: .headphones, charge: 0.8),
                DeviceBattery(name: "Magic Keyboard", kind: .keyboard, charge: 0.95),
            ],
            hasRead: true
        )
        .environment(\.keyboardInitialIndex, 1)
        .environment(\.locale, Locale(identifier: "en_US"))
        snapshotPanel(view, name: "devices-selected", dark: dark)
    }
}
