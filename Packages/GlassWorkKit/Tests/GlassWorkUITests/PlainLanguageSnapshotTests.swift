@testable import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

/// Screens whose words were written for someone who does not know computers, in English and Russian.
/// Pixel snapshots depend on the exact macOS and Xcode version, so they run locally only.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct PlainLanguageSnapshotTests {
    private nonisolated static let languages: [(AppLanguage, Bool)] = [
        (.english, true), (.english, false), (.russian, true), (.russian, false),
    ]

    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func page(_ content: some View) -> some View {
        content.frame(width: 680, height: 596, alignment: .top).background(MainChrome.windowFill)
    }

    private func photograph(_ name: String, _ language: AppLanguage, _ dark: Bool, _ view: () -> some View) {
        AppLocalization.$override.withValue(language) {
            snapshotPanel(view(), name: "\(name)-\(language == .russian ? "ru" : "en")", dark: dark)
        }
    }

    private func settingsFile(damaged: Bool, expanded: Bool) -> some View {
        SettingsPageScroll {
            SettingsFileSection(
                path: "~/Library/Application Support/GlassWork/settings.json",
                backups: damaged ? [] : [SettingsBackupRow(id: "1", title: "31 Oct 2026 at 03:12") {}],
                error: damaged ? "The data couldn’t be read because it isn’t in the correct format." : nil,
                isUnreadable: damaged,
                expanded: expanded,
                restoreLastWorking: damaged ? {} : nil,
                reveal: {}, reload: {}, export: {}, importFile: {}, reset: {}
            )
        }
    }

    @Test(arguments: languages)
    func damagedSettings(language: AppLanguage, dark: Bool) {
        photograph("damaged", language, dark) { page(settingsFile(damaged: true, expanded: false)) }
    }

    @Test(arguments: languages)
    func damagedSettingsDetails(language: AppLanguage, dark: Bool) {
        photograph("damaged-details", language, dark) { page(settingsFile(damaged: true, expanded: true)) }
    }

    @Test(arguments: languages)
    func settingsFileCollapsedAndOpen(language: AppLanguage, dark: Bool) {
        photograph("file", language, dark) { page(settingsFile(damaged: false, expanded: false)) }
        photograph("file-advanced", language, dark) { page(settingsFile(damaged: false, expanded: true)) }
    }

    /// A downloaded app has no source code: no card about Terminal, only the switch for updates.
    @Test(arguments: languages)
    func updates(language: AppLanguage, dark: Bool) {
        let status = AutoUpdateStatus(isInstalled: false, lastBuild: nil, nextCheck: now, nextBuild: now)
        func section(checkout: String?) -> some View {
            SettingsPageScroll {
                AutoUpdateSection(
                    status: status, hasLog: false, usesLocalBuild: false, checkoutPath: checkout, viewLog: {}
                ) {
                    SettingsToggleRow(loc("Check for updates automatically"), isOn: .constant(true))
                }
            }
        }
        photograph("updates", language, dark) { page(section(checkout: nil)) }
        photograph("updates-developer", language, dark) { page(section(checkout: "~/Developer/GlassWork")) }
    }

    @Test(arguments: languages)
    func dockAccessibility(language: AppLanguage, dark: Bool) {
        photograph("dock-access", language, dark) {
            DockFirstRunView(isTrusted: { false }, startingAt: .accessibility, proceed: {}, cancel: {})
        }
    }

    /// After "Open Settings": only now is there something to wait for.
    @Test(arguments: languages)
    func dockAccessibilityWaiting(language: AppLanguage, dark: Bool) {
        photograph("dock-access-waiting", language, dark) {
            DockFirstRunView(
                isTrusted: { false }, startingAt: .accessibility, waiting: true, proceed: {}, cancel: {}
            )
        }
    }

    /// The presets as the app offers them, each with its line.
    @Test(arguments: languages)
    func dockPresets(language: AppLanguage, dark: Bool) {
        let presets = DockPresetID.allCases.map { DockPresets.builtIn($0, exists: { _ in false }) }
        photograph("dock-presets", language, dark) {
            DockFirstRunView(presets: presets, isTrusted: { true }, startingAt: .preset, proceed: {}, cancel: {})
        }
    }

    /// The history off and empty: one state with the way to turn it on.
    @Test(arguments: languages)
    func clipboardOff(language: AppLanguage, dark: Bool) {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ClipboardStore(folder: folder)
        photograph("clipboard-off", language, dark) {
            ClipboardPanel(store: store, now: now).frame(width: 340)
        }
    }

    /// "Count on the icon" on: the picture of the menu bar shows the arrow with a count.
    @Test(arguments: languages)
    func hiddenCountInPreview(language: AppLanguage, dark: Bool) {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = SettingsStore(file: SettingsFile(url: folder.appending(path: "settings.json")))
        store.update {
            $0.hiding.isEnabled = true
            $0.hiding.showsHiddenCount = true
        }
        photograph("hidden-count", language, dark) {
            page(MenuBarOptionsView(store: store, monitor: SystemMonitor(), now: now, openShortcuts: {}))
        }
    }

    @Test(arguments: languages)
    func dockIntroduction(language: AppLanguage, dark: Bool) {
        photograph("dock-intro", language, dark) {
            DockFirstRunView(isTrusted: { false }, proceed: {}, cancel: {})
        }
    }

    @Test(arguments: languages)
    func windowTiles(language: AppLanguage, dark: Bool) {
        photograph("window-tiles", language, dark) {
            WindowTilesPane(
                isEnabled: .constant(true),
                showsPreview: .constant(true),
                dragsToIsland: .constant(true),
                isTrusted: true,
                takenShortcuts: [],
                openAccessibilitySettings: {}
            )
            .frame(width: 680, height: 640)
        }
    }

    @Test(arguments: languages)
    func timers(language: AppLanguage, dark: Bool) {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = EverydayStore(store: SnapshotStore(directory: folder))
        photograph("timers", language, dark) {
            TimersPanel(monitor: SystemMonitor(everyday: store)).frame(width: 340)
        }
    }

    /// No volumes and no memory reading yet: one divider, and words instead of zero bytes.
    @Test(arguments: languages)
    func panelsBeforeTheFirstReading(language: AppLanguage, dark: Bool) {
        photograph("disk-empty", language, dark) {
            DiskPanelContent(volumes: [], activity: nil, points: { _ in [] })
        }
        photograph("memory-empty", language, dark) {
            MemoryPanelContent(memory: nil, apps: [], points: [])
        }
    }
}
