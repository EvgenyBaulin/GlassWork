import AppKit
@testable import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

/// Pixel snapshots depend on the exact macOS and Xcode version, so they run locally only.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct DockSetupSnapshotTests {
    private let locale = Locale(identifier: "en_US")
    private let timeZone = TimeZone.gmt

    private func store(isOn: Bool, magnifies: Bool) -> SettingsStore {
        let folder = FileManager.default.temporaryDirectory.appending(path: "GlassWorkDockSetup-\(UUID().uuidString)")
        let store = SettingsStore(file: SettingsFile(url: folder.appending(path: "settings.json")))
        store.update { settings in
            settings = AppSettings()
            var dock = DockSettings()
            dock.isEnabled = isOn
            dock.hasSeenIntro = true
            dock.iconSize = 48
            dock.magnifies = magnifies
            dock.magnifiedSize = 96
            dock.showsRecents = true
            dock.activePreset = DockPresetID.everyday.rawValue
            let apps = (0 ..< 9).map { DockApp(path: "/Applications/Sample \($0).app", name: "Sample \($0)") }
            dock.items = [.app(.finder)] + apps.map(DockItem.app)
                + [.widget(.timers), .widget(.nowPlaying), .widget(.battery), .widget(.overview)]
                + [.stack(.downloads(name: "Downloads"))]
            settings.dock = dock
        }
        return store
    }

    /// The window's content area with the tabs above it, at the sizes of the design (632 wide, 568 high).
    private func harness(_ tab: DockTab, isOn: Bool, magnifies: Bool = true, dark: Bool) -> some View {
        VStack(alignment: .trailing, spacing: 16) {
            SetupSegments(options: DockTab.allCases, selection: .constant(tab), title: \.title).padding(.trailing, 10)
            // The system Dock's options are fixed, so this Mac's own settings do not change the pictures.
            DockSetupView(
                store: store(isOn: isOn, magnifies: magnifies), monitor: SystemMonitor(), tab: tab,
                system: DockSystemOptions()
            )
            .frame(width: 632, height: 568, alignment: .top)
        }
        .frame(width: 632, height: 612, alignment: .top)
        .background(
            dark
                ? Color(red: 0x24 / 255, green: 0x20 / 255, blue: 0x32 / 255)
                : Color(red: 241 / 255, green: 240 / 255, blue: 245 / 255)
        )
        .environment(\.hardware, .all)
        .environment(\.locale, locale)
        .environment(\.timeZone, timeZone)
    }

    @Test(arguments: [true, false])
    func appearance(dark: Bool) {
        snapshotPanel(harness(.appearance, isOn: true, dark: dark), name: "appearance", dark: dark)
    }

    @Test(arguments: [true, false])
    func magnificationOff(dark: Bool) {
        snapshotPanel(
            harness(.appearance, isOn: true, magnifies: false, dark: dark),
            name: "magnification-off",
            dark: dark
        )
    }

    @Test(arguments: [true, false])
    func items(dark: Bool) {
        snapshotPanel(harness(.items, isOn: true, dark: dark), name: "items", dark: dark)
    }

    @Test(arguments: [true, false])
    func itemsWithNewFolderButton(dark: Bool) {
        snapshotPanel(
            DockItemsView(store: store(isOn: true, magnifies: true), monitor: SystemMonitor())
                .padding(16).frame(width: 440).environment(\.locale, locale),
            name: "items-new-folder",
            dark: dark
        )
    }

    @Test(arguments: [true, false])
    func behaviour(dark: Bool) {
        snapshotPanel(harness(.behaviour, isOn: true, dark: dark), name: "behaviour", dark: dark)
    }

    @Test(arguments: [true, false])
    func off(dark: Bool) {
        snapshotPanel(harness(.appearance, isOn: false, dark: dark), name: "off", dark: dark)
    }
}
