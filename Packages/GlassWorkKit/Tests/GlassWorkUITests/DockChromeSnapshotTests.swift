import AppKit
import GlassWorkCore
@testable import GlassWorkUI
import SnapshotTesting
import SwiftUI
import Testing

@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct DockChromeSnapshotTests {
    private let apps = [
        DockApp(path: "/System/Applications/Notes.app", name: "Notes"),
        DockApp(path: "/System/Applications/Preview.app", name: "Preview"),
    ]

    private var actions: DockActions {
        DockActions(open: { _ in }, clickWidget: { _ in }, holdWidget: { _ in }, update: { _ in }, needsSpace: { _ in })
    }

    /// Bitmap snapshots cover layout and clipping. Composited Liquid Glass and window shadows need a live capture.
    private func snapshot(_ view: some View, name: String, dark: Bool, testName: String = #function) {
        let root = view.environment(\.colorScheme, dark ? .dark : .light)
            .background(dark ? Color(white: 0.12) : Color(white: 0.96))
        let host = NSHostingView(rootView: root)
        host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        host.frame = CGRect(origin: .zero, size: host.fittingSize)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.appearance = host.appearance
        window.contentView = host
        defer { window.close() }
        host.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        let record = ProcessInfo.processInfo.environment["GW_RECORD_SNAPSHOTS"] != nil
        withSnapshotTesting(record: record ? .all : .never) {
            assertSnapshot(
                of: host,
                as: .image(precision: 0.98),
                named: name + (dark ? "-dark" : "-light"),
                testName: testName
            )
        }
    }

    private func dock(open item: DockItem? = nil, pointer: Double? = nil) -> some View {
        var settings = DockSettings()
        settings.iconSize = 48
        settings.magnifiedSize = 80
        settings.magnifies = true
        settings.items = apps.map(DockItem.app) + (item.map { [$0] } ?? [])
        let state = DockLiveState(settings: settings)
        state.openCard = item?.id
        let size = DockBarLayout.windowSize(
            for: item == nil ? .magnified : .folder,
            count: settings.items.count,
            settings: settings
        )
        return DockView(state: state, monitor: SystemMonitor(), actions: actions, pointer: pointer)
            .frame(width: size.width, height: size.height)
            .padding(20)
    }

    @Test(arguments: [true, false])
    func bar(dark: Bool) {
        snapshot(dock(), name: "bar", dark: dark)
    }

    @Test(arguments: [true, false])
    func hoveredBar(dark: Bool) {
        snapshot(dock(pointer: 0), name: "hovered-bar", dark: dark)
    }

    @Test(arguments: [true, false])
    func folderAboveHoveredBar(dark: Bool) {
        snapshot(
            dock(open: .folder(AppFolder(name: "VPN", apps: apps)), pointer: 0),
            name: "folder",
            dark: dark
        )
    }

    @Test(arguments: [true, false])
    func stackAboveBar(dark: Bool) {
        let stack = DockStack(path: "/tmp/Sample", name: "Sample")
        snapshot(dock(open: .stack(stack)), name: "stack", dark: dark)
    }
}
