import AppKit
import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

/// Pixel snapshots depend on the exact macOS and Xcode version, so they run locally only.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct DockRunningSnapshotTests {
    private let pinned = (0 ..< 3).map { DockApp(path: "/Applications/Sample \($0).app", name: "Sample \($0)") }
    private let running = (3 ..< 6).map { DockApp(path: "/Applications/Sample \($0).app", name: "Sample \($0)") }

    private func dock(running apps: [DockApp]) -> some View {
        var settings = DockSettings()
        settings.iconSize = 48
        settings.items = pinned.map(DockItem.app) + [.widget(.stopwatch)]
        let state = DockLiveState(settings: settings)
        state.runningApps = apps
        state.running = Set(pinned.prefix(1).map(\.path))
        state.hidden = Set(apps.prefix(1).map(\.path))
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

    @Test(arguments: [true, false])
    func barWithRunningApps(dark: Bool) {
        snapshotPanel(dock(running: running), name: "running-section", dark: dark)
    }

    @Test(arguments: [true, false])
    func barWithoutRunningApps(dark: Bool) {
        snapshotPanel(dock(running: []), name: "no-running-section", dark: dark)
    }

    @Test(arguments: [true, false])
    func hoveredTileShowsTheCloseButton(dark: Bool) {
        let tile = RunningTile(app: running[0], size: 48, forcedHover: true, action: {}, quit: {}).padding(14)
        snapshotPanel(tile, name: "close-hovered", dark: dark)
    }

    @Test(arguments: [true, false], [24.0, 48.0, 96.0])
    func closeButtonOverAPaleIcon(dark: Bool, size: Double) {
        let tile = RoundedRectangle(cornerRadius: 10)
            .fill(.white)
            .frame(width: size, height: size)
            .overlay(alignment: .topLeading) {
                DockCloseButton(name: "Sample", size: size, action: {})
                    .offset(x: -4, y: -4)
            }
            .padding(14)
        snapshotPanel(tile, name: "pale-icon-\(Int(size))", dark: dark)
    }

    @Test(arguments: [true, false])
    func tileAtRestHasNoCloseButton(dark: Bool) {
        let tile = RunningTile(app: running[0], size: 48, forcedHover: false, action: {}, quit: {}).padding(14)
        snapshotPanel(tile, name: "close-rest", dark: dark)
    }
}
