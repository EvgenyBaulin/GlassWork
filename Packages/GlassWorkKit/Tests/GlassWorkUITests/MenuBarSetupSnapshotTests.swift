import AppKit
@testable import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

/// Pixel snapshots depend on the exact macOS and Xcode version, so they run locally only.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct MenuBarSetupSnapshotTests {
    private let locale = Locale(identifier: "en_US")
    private let timeZone = TimeZone.gmt
    /// 2 November 2026, 09:41 in the fixture's time zone.
    private let now = Date(timeIntervalSince1970: 1_793_612_460)

    private func store() -> SettingsStore {
        let folder = FileManager.default.temporaryDirectory.appending(path: "GlassWorkSetup-\(UUID().uuidString)")
        let store = SettingsStore(file: SettingsFile(url: folder.appending(path: "settings.json")))
        let bar: [ModuleID] = [.cpu, .memory, .battery]
        let list: [ModuleID] = [.wifi, .network, .disk, .gpu, .git, .docker]
        store.update { settings in
            settings = AppSettings()
            for index in settings.modules.indices {
                let id = settings.modules[index].id
                settings.modules[index].mode = bar.contains(id) ? .menuBar : list.contains(id) ? .hubOnly : .off
            }
            settings.move(bar, to: .menuBar, before: nil)
            settings.update(.cpu) { $0.style = .graphAndFigure }
            settings.update(.memory) { $0.style = .labelled }
            settings.shortcuts.set(.hiddenBar, to: GlobalShortcut([.control, .option], .letterH))
            settings.shortcuts.set(.searchMenuBar, to: GlobalShortcut([.control, .option], GlobalShortcut.Key(code: 3)))
        }
        return store
    }

    /// The window's content area with the tabs above it, at the sizes of the design (632 wide, 568 high).
    private func harness(_ tab: MenuBarTab, dark: Bool) -> some View {
        let store = store()
        // Keep the monitor stopped: system and developer readings stay empty on every machine.
        let monitor = SystemMonitor()
        return VStack(alignment: .trailing, spacing: 16) {
            MenuBarTabs(selection: .constant(tab)).padding(.trailing, 10)
            Group {
                switch tab {
                case .items:
                    MenuBarSetupView(
                        store: store,
                        monitor: monitor,
                        selection: .constant(.cpu),
                        now: now,
                        openOptions: { _ in }
                    )
                case .hiddenBar:
                    HiddenBarListsView(model: HiddenBarModel(), isHidingOn: .constant(true))
                case .options:
                    MenuBarOptionsView(store: store, monitor: monitor, now: now, openShortcuts: {})
                }
            }
            .frame(width: 632, height: 568, alignment: .top)
        }
        .frame(width: 632, height: 612, alignment: .top)
        .background(window(dark: dark))
        .environment(\.hardware, .all)
        .environment(\.locale, locale)
        .environment(\.timeZone, timeZone)
    }

    /// What the window shows behind its content: the glass over the wallpaper.
    private func window(dark: Bool) -> Color {
        dark
            ? Color(red: 0x24 / 255, green: 0x20 / 255, blue: 0x32 / 255)
            : Color(red: 241 / 255, green: 240 / 255, blue: 245 / 255)
    }

    @Test(arguments: [true, false])
    func items(dark: Bool) {
        snapshotPanel(harness(.items, dark: dark), name: "items", dark: dark)
    }

    @Test(arguments: [true, false])
    func options(dark: Bool) {
        snapshotPanel(harness(.options, dark: dark), name: "options", dark: dark)
    }
}
