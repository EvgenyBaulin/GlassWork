import AppKit
@testable import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

/// The main window's frame at the size of the design (a 900 × 640 window on a 960 × 700 wallpaper).
/// Pixel snapshots depend on the exact macOS and Xcode version, so they run locally only.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct MainChromeSnapshotTests {
    private func window(start: MainRoute, then: MainRoute? = nil, dark: Bool) -> some View {
        let navigation = MainNavigation(start: start)
        if let then { navigation.go(to: then) }
        return MainWindowView(navigation: navigation) { route in
            Color.clear.mainHeaderAccessory {
                if route.section == .menuBar { MenuBarTabs(selection: .constant(.items)) }
            }
        }
        .frame(width: 900, height: 640)
        .clipShape(.rect(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(.white.opacity(0x1F / 255.0), lineWidth: 1) }
        .shadow(color: .black.opacity(0x59 / 255.0), radius: 25, y: 20)
        .frame(width: 960, height: 700)
        .background { SetupWallpaper(angle: 135.80693) }
        .environment(\.colorScheme, dark ? .dark : .light)
    }

    @Test(arguments: [true, false])
    func menuBarSelected(dark: Bool) {
        snapshotPanel(window(start: MainRoute(section: .menuBar), dark: dark), name: "menu-bar", dark: dark)
    }

    @Test(arguments: [true, false])
    func appsSelectedWithHistory(dark: Bool) {
        let view = window(start: MainRoute(section: .overview), then: MainRoute(section: .apps), dark: dark)
        snapshotPanel(view, name: "apps-history", dark: dark)
    }
}
