import AppKit
@testable import GlassWorkCore
@testable import GlassWorkUI
import SnapshotTesting
import SwiftUI
import Testing

/// The main window's frame at the size of the design (a 900 × 640 window on a 960 × 700 wallpaper).
/// Pixel snapshots depend on the exact macOS and Xcode version, so they run locally only.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct MainChromeSnapshotTests {
    /// The real window: the sidebar list and the toolbar are AppKit views that draw only inside a window.
    private func settle(_ window: NSWindow) {
        _ = NSApplication.shared
        for _ in 0 ..< 40 {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.1))
            window.contentView?.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
        }
    }

    private func snapshotWindow(
        start: MainRoute,
        then: MainRoute? = nil,
        dark: Bool,
        name: String,
        testName: String = #function
    ) {
        let navigation = MainNavigation(start: start)
        if let then { navigation.go(to: then) }
        let root = MainWindowView(navigation: navigation) { route in
            Color.clear.mainHeaderAccessory {
                if route.section == .menuBar { MenuBarTabs(selection: .constant(.items)) }
            }
        }
        let window = NSWindow(contentViewController: NSHostingController(rootView: root))
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.toolbarStyle = .unified
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.setContentSize(CGSize(width: 900, height: 640))
        window.title = navigation.route.title
        window.makeKeyAndOrderFront(nil)
        settle(window)
        snapshotView(window, name: name, dark: dark, testName: testName)
        window.close()
    }

    @Test(arguments: [true, false])
    func menuBarSelected(dark: Bool) {
        snapshotWindow(start: MainRoute(section: .menuBar), dark: dark, name: "menu-bar")
    }

    @Test(arguments: [true, false])
    func appsSelectedWithHistory(dark: Bool) {
        snapshotWindow(
            start: MainRoute(section: .overview),
            then: MainRoute(section: .apps),
            dark: dark,
            name: "apps-history"
        )
    }
}

/// Snapshots a window as the window server draws it. The sidebar list and the toolbar are AppKit views that
/// `cacheDisplay` leaves blank, so the window is captured with `screencapture`.
@MainActor
func snapshotView(
    _ window: NSWindow,
    name: String,
    dark: Bool,
    fileID: StaticString = #fileID,
    file: StaticString = #filePath,
    testName: String = #function,
    line: UInt = #line,
    column: UInt = #column
) {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("gw-\(UUID().uuidString).png")
    defer { try? FileManager.default.removeItem(at: url) }
    var captured: NSImage?
    for _ in 0 ..< 5 where captured == nil {
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        let capture = Process()
        capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        capture.arguments = ["-x", "-o", "-l", String(window.windowNumber), url.path]
        guard (try? capture.run()) != nil else { return }
        capture.waitUntilExit()
        captured = NSImage(contentsOf: url)
    }
    guard let image = captured else {
        withKnownIssue("The window server could not capture the window") {
            Issue.record("The window could not be captured")
        }
        return
    }
    let record = ProcessInfo.processInfo.environment["GW_RECORD_SNAPSHOTS"] != nil
    withSnapshotTesting(record: record ? .all : .missing) {
        assertSnapshot(
            of: image,
            as: .image(precision: 0.9, perceptualPrecision: 0.9),
            named: name + (dark ? "-dark" : "-light"),
            fileID: fileID,
            file: file,
            testName: testName,
            line: line,
            column: column
        )
    }
}
