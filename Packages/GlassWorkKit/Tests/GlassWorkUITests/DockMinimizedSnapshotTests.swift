import AppKit
import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

/// Pixel snapshots depend on the exact macOS and Xcode version, so they run locally only.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct DockMinimizedSnapshotTests {
    private let pinned = (0 ..< 3).map { DockApp(path: "/Applications/Sample \($0).app", name: "Sample \($0)") }

    private var windows: [DockMinimizedWindow] {
        [
            DockMinimizedWindow(id: 1, pid: 1, app: pinned[0], title: "Notes"),
            DockMinimizedWindow(id: 2, pid: 2, app: pinned[1], title: "Quarterly report"),
            DockMinimizedWindow(id: 3, pid: 2, app: pinned[1]),
        ]
    }

    private func dock(intoApp: Bool) -> some View {
        var settings = DockSettings()
        settings.iconSize = 48
        settings.items = pinned.map(DockItem.app) + [.widget(.stopwatch)]
        let state = DockLiveState(settings: settings)
        state.running = Set(pinned.map(\.path))
        state.minimized = windows
        state.minimizesIntoApp = intoApp
        let size = DockBarLayout.windowSize(for: .rest, count: state.arrangement.slots.count, settings: settings)
        let view = DockView(
            state: state,
            monitor: SystemMonitor(),
            actions: DockActions(
                open: { _ in },
                clickWidget: { _ in },
                holdWidget: { _ in },
                update: { _ in },
                needsSpace: { _ in }
            )
        )
        return view.frame(width: size.width, height: size.height)
    }

    /// A plain drawing in place of what macOS would capture.
    private func picture() -> CGImage? {
        let context = CGContext(
            data: nil, width: 160, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
        context?.setFillColor(CGColor(red: 0.3, green: 0.5, blue: 0.8, alpha: 1))
        context?.fill(CGRect(x: 0, y: 0, width: 160, height: 100))
        context?.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context?.fill(CGRect(x: 0, y: 82, width: 160, height: 18))
        return context?.makeImage()
    }

    @Test(arguments: [true, false])
    func barWithMinimizedSection(dark: Bool) {
        snapshotPanel(dock(intoApp: false), name: "minimized-section", dark: dark)
    }

    @Test(arguments: [true, false])
    func barWithWindowsCountedIntoApps(dark: Bool) {
        snapshotPanel(dock(intoApp: true), name: "minimized-into-app", dark: dark)
    }

    @Test(arguments: [true, false])
    func tileWithAPicture(dark: Bool) {
        let tile = MinimizedTile(window: windows[0], picture: picture(), size: 64, action: {}).padding(14)
        snapshotPanel(tile, name: "minimized-picture", dark: dark)
    }

    @Test func theSectionStandsBeforeTheTrash() {
        var settings = DockSettings()
        settings.items = pinned.map(DockItem.app)
        let state = DockLiveState(settings: settings)
        state.minimized = windows
        let slots = state.arrangement.slots
        #expect(Array(slots.suffix(4)) == windows.map(DockSlot.minimized) + [.trash])
        state.minimizesIntoApp = true
        #expect(!state.arrangement.slots.contains(.minimized(windows[0])))
    }
}
