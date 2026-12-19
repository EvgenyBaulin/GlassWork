import AppKit
import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

private struct UpdatesPreviewSource: UpdateSource {
    let id: UpdateSourceID
    let rows: [AvailableUpdate]
    var fails = false
    var timeout: TimeInterval { 2 }

    func check() async throws -> [AvailableUpdate] {
        if fails { throw UpdateError.httpStatus(503) }
        return rows.filter { $0.source == id }
    }
}

private struct UpdatesPreviewRunner: ProcessRunning {
    func run(_: String, arguments _: [String], timeout _: TimeInterval) async throws -> ProcessOutput {
        try await Task.sleep(for: .seconds(3600))
        return ProcessOutput(status: 0, stdout: "", stderr: "")
    }
}

@MainActor
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct UpdatesSnapshotTests {
    private func row(
        _ name: String, source: UpdateSourceID,
        action: UpdateAction = .command(argv: ["/test/update"], needsTerminal: false)
    ) -> AvailableUpdate {
        AvailableUpdate(
            id: name, source: source, name: name, installedVersion: "1.8.2", latestVersion: "2.0.1", action: action
        )
    }

    private func sample(empty: Bool = false) async -> UpdatesModel {
        let rows = empty ? [] : [
            row("macOS", source: .macOS, action: .openURL(URL(string: "x-apple.systempreferences:")!)),
            row("Pages", source: .appStore, action: .openURL(URL(string: "https://apps.apple.com")!)),
            row("wget", source: .homebrew),
            row("Editor", source: .sparkle, action: .openApp(URL(filePath: "/System/Applications/TextEdit.app"))),
            row("TypeScript", source: .npm),
            row("Coding CLI", source: .codingTools),
        ]
        let sources = UpdateSourceID.allCases.map {
            UpdatesPreviewSource(id: $0, rows: rows, fails: !empty && $0 == .pipx)
        }
        let checked = Date().addingTimeInterval(-301)
        let store = UpdatesStore(sources: sources, now: { checked })
        await store.check()
        return UpdatesModel(store: store, runner: UpdatesPreviewRunner())
    }

    @Test(arguments: [false, true], [false, true])
    func panel(dark: Bool, russian: Bool) async throws {
        let model = await sample()
        let update = try #require(model.updates.first { $0.source == .npm })
        let task = Task { await model.run(update) }
        while !model.hasRunningUpdate { await Task.yield() }
        defer { task.cancel() }
        AppLocalization.$override.withValue(russian ? .russian : .english) {
            snapshotPanel(UpdatesPanel(model: model), name: "panel-\(russian ? "ru" : "en")", dark: dark)
        }
    }

    @Test(arguments: [false, true], [false, true])
    func empty(dark: Bool, russian: Bool) async {
        let model = await sample(empty: true)
        AppLocalization.$override.withValue(russian ? .russian : .english) {
            snapshotPanel(UpdatesPanel(model: model), name: "empty-\(russian ? "ru" : "en")", dark: dark)
        }
    }

    @Test(arguments: [false, true], [false, true])
    func hub(dark: Bool, russian: Bool) async {
        let monitor = SystemMonitor()
        let fixture = await sample()
        // A tile uses the same content builder and layout as every other module.
        AppLocalization.$override.withValue(russian ? .russian : .english) {
            snapshotPanel(
                HubTileBody(
                    setting: ModuleSettings(id: .updates, mode: .hubOnly, style: .figure),
                    content: .updates(count: fixture.count, checked: fixture.store.lastCheckDate),
                    monitor: monitor
                ).frame(width: 160),
                name: "hub-\(russian ? "ru" : "en")", dark: dark
            )
        }
    }

    @Test(arguments: [false, true], [false, true])
    func menuBarStyles(dark: Bool, russian: Bool) {
        let monitor = SystemMonitor()
        AppLocalization.$override.withValue(russian ? .russian : .english) {
            let content = VStack(alignment: .leading, spacing: 10) {
                ForEach([0, 7], id: \.self) { count in
                    HStack(spacing: 10) {
                        ForEach(DisplayStyle.allCases, id: \.self) { style in
                            MenuBarItemPreview(
                                module: .updates, style: style,
                                content: .updates(count: count, checked: nil), numbers: .compact, monitor: monitor
                            )
                        }
                    }
                }
            }.padding(12)
            snapshotPanel(content, name: "styles-\(russian ? "ru" : "en")", dark: dark)
        }
    }
}

@MainActor
struct UpdatesTextTests {
    @Test func relativeTimeInBothLanguages() {
        let date = Date(timeIntervalSince1970: 10000)
        AppLocalization.$override.withValue(.english) {
            #expect(UpdatesText.checked(nil, now: date) == "Not checked yet")
            #expect(UpdatesText.checked(date, now: date) == "Checked just now")
            #expect(UpdatesText.checked(date, now: date.addingTimeInterval(300)) == "Checked 5 min ago")
            #expect(UpdatesText.checked(date, now: date.addingTimeInterval(7200)) == "Checked 2 h ago")
            #expect(UpdatesText.checked(date, now: date.addingTimeInterval(172_800)) == "Checked 2 d ago")
        }
    }

    /// Toolchains that do not compile the String Catalog into .lproj folders have no Russian strings.
    @Test(.enabled(if: AppLocalization.available.contains("ru")))
    func relativeTimeInRussian() {
        let date = Date(timeIntervalSince1970: 10000)
        AppLocalization.$override.withValue(.russian) {
            #expect(UpdatesText.checked(date, now: date.addingTimeInterval(300)) == "Проверено 5 мин назад")
        }
    }

    @Test func hiddenAtZeroAndSymbolWithCount() {
        #expect(ItemContent.updates(count: 0, checked: nil, options: [ModuleOption.hideWhenIdle: "true"]).isHidden)
        #expect(!ItemContent.updates(count: 1, checked: nil, options: [ModuleOption.hideWhenIdle: "true"]).isHidden)
        #expect(ItemContent.updates(count: 0, checked: nil).figure.isEmpty)
        #expect(ItemContent.updates(count: 7, checked: nil).figure == "7")
        #expect(ModuleID.updates.isAvailable)
        #expect(ModuleID.updates.symbol == "arrow.down.circle")
    }
}
