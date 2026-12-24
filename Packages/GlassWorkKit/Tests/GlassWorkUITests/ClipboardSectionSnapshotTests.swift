import AppKit
@testable import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

/// Pixel snapshots depend on the exact macOS and Xcode version, so they run locally only.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct ClipboardSectionSnapshotTests {
    private let now = sampleNow

    private func entry(
        _ kind: ClipboardKind,
        _ text: String,
        app: String,
        age: TimeInterval,
        size: Int? = nil
    ) -> ClipboardEntry {
        var entry = ClipboardEntry(
            kind: kind,
            text: text,
            byteCount: size ?? text.utf8.count,
            appName: app,
            date: now.addingTimeInterval(-age),
            fingerprint: "\(kind)-\(text)"
        )
        if kind == .image {
            entry.pixelWidth = 1440
            entry.pixelHeight = 900
        }
        return entry
    }

    /// The tabs of types that are no longer saved go away, in the panel and in the main window.
    @Test(arguments: [true, false])
    func tabsOfUnsavedTypesAreHidden(dark: Bool) {
        let store = store()
        var settings = ClipboardSettings()
        settings.isRecording = true
        settings.setSaves(.image, false)
        settings.setSaves(.file, false)
        store.apply(settings)
        let view = ClipboardPanel(store: store, now: now)
            .environment(\.locale, Locale(identifier: "en_US"))
        snapshotPanel(view, name: "unsaved-types", dark: dark)
    }

    /// The history of the design: one pinned entry, then one of each kind, newest first.
    private func store(empty: Bool = false) -> ClipboardStore {
        let store = ClipboardStore(folder: sampleFolder())
        var settings = ClipboardSettings()
        settings.isRecording = true
        store.apply(settings)
        guard !empty else { return store }
        let meeting = "Meeting moved to 15:00 — see you in room 4.12.\n"
            + "Bring the launch checklist and the staging link, Anna joins from Berlin.\n"
            + "If the demo build is not ready by 14:30, we show the Figma prototype instead.\n"
            + "Ship on Thursday.\nRoom 4.12, second floor.\nCoffee is on the team.\nSee you there."
        let samples = [
            entry(.text, "ssh deploy@pocket-api.dev", app: "Terminal", age: 86400 * 3),
            entry(.color, "#6B5BB5", app: "Figma", age: 1200),
            entry(.file, "/Users/me/Documents/invoice-oct.pdf", app: "Finder", age: 720, size: 84000),
            entry(.image, "", app: "Screenshot", age: 360, size: 1_200_000),
            entry(.text, meeting, app: "Messages", age: 240),
            entry(.link, "https://github.com/acme/glasswork/pull/42", app: "Safari", age: 60),
        ]
        samples.forEach { store.add(ClipboardCapture(entry: $0)) }
        if let pinned = store.history.entries.first(where: { $0.appName == "Terminal" }) {
            store.togglePin(pinned)
        }
        return store
    }

    private func harness(
        _ store: ClipboardStore,
        selecting kind: ClipboardKind? = nil,
        query: String = "",
        width: CGFloat = 680,
        dark: Bool
    ) -> some View {
        let selection = kind.flatMap { kind in store.history.entries.first { $0.kind == kind }?.id }
        return ClipboardSection(store: store, now: now, query: query, selection: selection)
            .frame(width: width, height: 596, alignment: .top)
            .background(
                dark
                    ? Color(red: 0x24 / 255, green: 0x20 / 255, blue: 0x32 / 255)
                    : Color(red: 241 / 255, green: 240 / 255, blue: 245 / 255)
            )
            .environment(\.locale, Locale(identifier: "en_US"))
            .environment(\.timeZone, .gmt)
    }

    @Test(arguments: [true, false])
    func newestChosen(dark: Bool) {
        snapshotPanel(harness(store(), dark: dark), name: "newest", dark: dark)
    }

    @Test(arguments: [ClipboardKind.text, .image, .color, .file], [true, false])
    func chosen(kind: ClipboardKind, dark: Bool) {
        snapshotPanel(harness(store(), selecting: kind, dark: dark), name: kind.rawValue, dark: dark)
    }

    @Test(arguments: [true, false])
    func empty(dark: Bool) {
        snapshotPanel(harness(store(empty: true), dark: dark), name: "empty", dark: dark)
    }

    @Test(arguments: [true, false])
    func noMatches(dark: Bool) {
        snapshotPanel(harness(store(), query: "zzz", dark: dark), name: "no-matches", dark: dark)
    }

    @Test(arguments: [true, false])
    func widerWindow(dark: Bool) {
        snapshotPanel(harness(store(), width: 1000, dark: dark), name: "wide", dark: dark)
    }

    @Test(arguments: [true, false])
    func singleWordAndLine(dark: Bool) {
        let store = store(empty: true)
        store.add(ClipboardCapture(entry: entry(.text, "Hello", app: "TextEdit", age: 60)))
        snapshotPanel(harness(store, dark: dark), name: "singular", dark: dark)
    }

    @Test func newestEntryIsChosenFirst() {
        let store = store()

        #expect(store.history.entries.first?.kind == .link)
    }
}
