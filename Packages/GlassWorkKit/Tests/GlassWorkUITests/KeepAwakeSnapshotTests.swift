import AppKit
import Foundation
@testable import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

/// Keep Awake when it turned on by itself: the Hub tile and the Dock card say why, and the Settings list of apps.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct KeepAwakeSnapshotTests {
    private func monitor(reason: KeepAwakeReason?) -> SystemMonitor {
        let monitor = SystemMonitor()
        monitor.everyday.isKeepingAwake = true
        monitor.everyday.keepAwakeReason = reason
        return monitor
    }

    private func tile(_ reason: KeepAwakeReason?) -> some View {
        HubTileFace(
            setting: ModuleSettings(id: .keepAwake, mode: .menuBar, style: .figure),
            monitor: monitor(reason: reason)
        )
        .frame(width: 170)
        .padding(10)
    }

    @Test(arguments: [true, false])
    func hubTileSaysWhy(dark: Bool) {
        assertPanel(tile(.app("Xcode")), width: 190, dark: dark, name: "keepawake-hub-app")
        assertPanel(tile(.agents), width: 190, dark: dark, name: "keepawake-hub-agents")
    }

    @Test(arguments: [true, false])
    func hubTileTurnedOnByHand(dark: Bool) {
        assertPanel(tile(nil), width: 190, dark: dark, name: "keepawake-hub-manual")
    }

    @Test(arguments: [true, false])
    func dockCardSaysWhy(dark: Bool) {
        let state = KeepAwakeCardState(
            isOn: true, ends: nil, reason: .building, keepsDisplayOn: true, blockers: []
        )
        assertPanel(
            DockKeepAwakeCardContent(state: state, locale: Locale(identifier: "en_US")),
            dark: dark, name: "dock-keepawake-building"
        )
    }

    @Test(arguments: [true, false])
    func appList(dark: Bool) {
        let view = Form {
            KeepAwakeAppList(
                apps: [
                    KeepAwakeApp(id: "com.apple.dt.Xcode", name: "Xcode"),
                    KeepAwakeApp(id: "com.example.render", name: "com.example.render"),
                ],
                isOn: true
            )
        }
        .formStyle(.grouped)
        .frame(width: 620, height: 260)
        snapshotPanel(view, name: "keepawake-apps", dark: dark)
    }

    @Test(arguments: [true, false])
    func emptyAppList(dark: Bool) {
        let view = Form { KeepAwakeAppList(apps: [], isOn: false) }
            .formStyle(.grouped)
            .frame(width: 620, height: 200)
        snapshotPanel(view, name: "keepawake-apps-empty", dark: dark)
    }
}
