@testable import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

private let galleryPanels = ModuleID.allCases.filter { PanelCoverage.of($0) == .gallery }

struct PanelCoverageTests {
    @MainActor
    @Test(arguments: ModuleID.allCases)
    func everyPanelIsPhotographed(module: ModuleID) {
        switch PanelCoverage.of(module) {
        case .clickAction:
            #expect(module.isClickAction)
        case .gallery:
            #expect(!module.isClickAction)
            for theme in ["en-dark", "en-light", "ru-dark", "ru-light"] {
                let file = Coverage.testsFolder
                    .appending(path: "__Snapshots__/PanelGallerySnapshotTests/panel.\(module.rawValue)-\(theme).png")
                #expect(FileManager.default.fileExists(atPath: file.path), "no snapshot \(file.lastPathComponent)")
            }
        case let .elsewhere(files):
            #expect(!module.isClickAction)
            #expect(!files.isEmpty)
            for file in files {
                #expect(Coverage.hasSnapshots(file), "no snapshot \(file)")
            }
        }
    }
}

/// Every panel as it opens before anything has been read: no data, no permission, nothing added yet.
@MainActor
@Suite(.serialized, .enabled(if: Coverage.snapshotsAreOn))
struct PanelGallerySnapshotTests {
    private func render(_ view: some View, name: String, language: AppLanguage, dark: Bool, testName: String) {
        let root = view
            .frame(width: 340)
            .fixedSize(horizontal: false, vertical: true)
            .scrollIndicators(.never)
            .environment(\.locale, Coverage.locale(language))
            .environment(\.hardware, .all)
            // Without it the Fans panel is empty; no helper is installed in this one.
            .environment(
                \.fanControl,
                FanControlModel(store: Coverage.settings(), installer: nil, readSensors: { nil }, isOnAC: { true })
            )
        snapshotPanel(
            root, name: "\(name)-\(Coverage.suffix(language))", dark: dark, testName: testName
        )
    }

    @Test(arguments: galleryPanels, [true, false])
    func panel(module: ModuleID, dark: Bool) {
        for language in Coverage.languages {
            AppLocalization.$override.withValue(language) {
                if module == .network {
                    // `NetworkPanel` itself reads this Mac's address, which no committed picture may show.
                    render(
                        NetworkPanelContent(network: nil, points: { _, _ in [] }, localIP: nil),
                        name: module.rawValue, language: language, dark: dark, testName: "panel"
                    )
                } else {
                    render(
                        ModulePanel(module: module, monitor: Coverage.monitor()),
                        name: module.rawValue, language: language, dark: dark, testName: "panel"
                    )
                }
            }
        }
    }

    @Test(arguments: [DataAccess.notAsked, .denied], [true, false])
    func permissionMissing(access: DataAccess, dark: Bool) {
        for language in Coverage.languages {
            AppLocalization.$override.withValue(language) {
                let calendar = CalendarPanelContent(
                    access: access, isLoaded: false, events: [], now: Coverage.now, request: {}, openSettings: {}
                )
                let endsIn = EndsInPanelContent(
                    access: access, events: [], now: Coverage.now, request: {}, openSettings: {}
                )
                let todos = TodosPanelContent(
                    access: access, todos: [], lists: [], destination: nil, now: Coverage.now,
                    toggle: { _, _ in }, add: { _, _ in }, request: {}, openSettings: {}
                )
                let name = access.rawValue
                render(calendar, name: "calendar-\(name)", language: language, dark: dark, testName: "permission")
                render(endsIn, name: "endsIn-\(name)", language: language, dark: dark, testName: "permission")
                render(todos, name: "todos-\(name)", language: language, dark: dark, testName: "permission")
            }
        }
    }
}
