@testable import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

private let themes = ["en-dark", "en-light", "ru-dark", "ru-light"]

private let allDestinations = SettingsPageSamples.pages + SettingsPageSamples.modules.map(SettingsDestination.module)

struct SettingsCoverageTests {
    /// A new page or module must appear in the gallery and have its pictures.
    @MainActor
    @Test(arguments: allDestinations)
    func everySettingsPageIsPhotographed(page: SettingsDestination) {
        let suite = "__Snapshots__/SettingsGallerySnapshotTests"
        for tab in SettingsPageSamples.tabs(page) {
            for theme in themes {
                let name = [SettingsPageSamples.name(page), tab, theme].filter { !$0.isEmpty }.joined(separator: "-")
                let test = if case .module = page { "module" } else { "page" }
                let file = Coverage.testsFolder.appending(path: "\(suite)/\(test).\(name).png")
                #expect(FileManager.default.fileExists(atPath: file.path), "no snapshot \(file.lastPathComponent)")
            }
        }
    }

    /// The fixed list above against the switch in `SettingsPageSamples.name`, which the compiler keeps complete.
    @MainActor
    @Test func pageNamesAreUnique() {
        // Pages and modules are photographed by different tests, so only names within one kind may not repeat.
        for destinations in [SettingsPageSamples.pages, SettingsPageSamples.modules.map(SettingsDestination.module)] {
            let names = destinations.map(SettingsPageSamples.name)
            #expect(Set(names).count == names.count)
        }
        #expect(SettingsPageSamples.modules.count + ModuleID.allCases.filter(\.isDockOnly).count
            == ModuleID.allCases.count)
    }
}

/// Every Settings page and tab, in both languages and both appearances, as the main window's content area shows it.
@MainActor
@Suite(.serialized, .enabled(if: Coverage.snapshotsAreOn))
struct SettingsGallerySnapshotTests {
    private func render(_ page: SettingsDestination, height: CGFloat, testName: String) {
        for tab in SettingsPageSamples.tabs(page) {
            for language in Coverage.languages {
                for dark in [true, false] {
                    AppLocalization.$override.withValue(language) {
                        let view = SettingsPageSamples.view(page, tab: tab)
                            // The point fields under the fan curve settle a few points apart from run to run, so
                            // that tab stops at the chart; `FanSnapshotTests` shows the whole of it.
                            .frame(width: 680, height: tab == "curves" ? 520 : height, alignment: .top)
                            .clipped()
                            .background(MainChrome.windowFill)
                            .environment(\.locale, Coverage.locale(language))
                            .environment(\.timeZone, .gmt)
                            .environment(\.hardware, .all)
                            .scrollIndicators(.never)
                        let name = [SettingsPageSamples.name(page), tab, Coverage.suffix(language)]
                            .filter { !$0.isEmpty }.joined(separator: "-")
                        snapshotPanel(view, name: name, dark: dark, testName: testName)
                    }
                }
            }
        }
    }

    @Test(arguments: SettingsPageSamples.pages)
    func page(page: SettingsDestination) {
        render(page, height: 700, testName: "page")
    }

    @Test(arguments: SettingsPageSamples.modules)
    func module(module: ModuleID) {
        render(.module(module), height: 760, testName: "module")
    }
}
