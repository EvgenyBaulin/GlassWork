@testable import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

/// Hiding as a beta feature: its switch, the pages while it is off, and the search then.
/// Pixel snapshots depend on the exact macOS and Xcode version, so they run locally only.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct HidingBetaSnapshotTests {
    private nonisolated static let languages: [(AppLanguage, Bool)] = [
        (.english, true), (.english, false), (.russian, true), (.russian, false),
    ]

    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func page(_ content: some View) -> some View {
        content.frame(width: 680, height: 596, alignment: .top)
            .background(MainChrome.windowFill)
            .environment(\.hardware, .all)
    }

    private func photograph(_ name: String, _ language: AppLanguage, _ dark: Bool, _ view: () -> some View) {
        AppLocalization.$override.withValue(language) {
            snapshotPanel(view(), name: "\(name)-\(language == .russian ? "ru" : "en")", dark: dark)
        }
    }

    private func options(isOn: Bool) -> some View {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let store = SettingsStore(file: SettingsFile(url: folder.appending(path: "settings.json")))
        store.update { $0.hiding.isEnabled = isOn }
        return page(MenuBarOptionsView(store: store, monitor: SystemMonitor(), now: now, openShortcuts: {}))
    }

    @Test(arguments: languages)
    func optionsWithHidingOff(language: AppLanguage, dark: Bool) {
        photograph("options-off", language, dark) { options(isOn: false) }
    }

    @Test(arguments: languages)
    func optionsWithHidingOn(language: AppLanguage, dark: Bool) {
        photograph("options-on", language, dark) { options(isOn: true) }
    }

    @Test(arguments: languages)
    func listsWithHidingOff(language: AppLanguage, dark: Bool) {
        photograph("lists-off", language, dark) {
            page(HiddenBarListsView(model: HiddenBarModel(), isHidingOn: .constant(false)).padding(20))
        }
    }

    @Test(arguments: languages)
    func badge(language: AppLanguage, dark: Bool) {
        photograph("badge", language, dark) {
            BetaBadge().padding(12).background(MainChrome.windowFill)
        }
    }

    @Test(arguments: languages)
    func searchWithHidingOff(language: AppLanguage, dark: Bool) {
        photograph("search-off", language, dark) {
            let state = MenuBarSearchState(isHidingOn: false, onActivate: { _ in }, onOpenSettings: {})
            state.load(
                [MenuBarEntry(pid: 1, index: 0, appName: "Zoom", title: "Zoom", minX: 600, width: 26)],
                separatorMaxX: nil,
                alwaysHiddenMaxX: nil
            )
            return MenuBarSearchView(state: state).background(MainChrome.windowFill)
        }
    }
}
