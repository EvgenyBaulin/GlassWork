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
    func run(_ executable: String, arguments: [String], timeout: TimeInterval) async throws -> ProcessOutput {
        try await run(executable, arguments: arguments, timeout: timeout, onOutput: { _ in })
    }

    func run(
        _: String, arguments: [String], timeout _: TimeInterval,
        onOutput: @escaping @Sendable (String) -> Void
    ) async throws -> ProcessOutput {
        if arguments == ["fail"] { return ProcessOutput(status: 1, stdout: "", stderr: "Download failed. Try again.") }
        onOutput("Installing dependencies…")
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

    func sample(empty: Bool = false) async -> UpdatesModel {
        let rows = empty ? [] : [
            row("macOS", source: .macOS, action: .openURL(URL(string: "x-apple.systempreferences:")!)),
            row("Pages", source: .appStore, action: .openURL(URL(string: "https://apps.apple.com")!)),
            row("wget", source: .homebrew),
            row("Terminal app", source: .homebrew, action: .command(argv: ["/brew", "upgrade"], needsTerminal: true)),
            row("Editor", source: .sparkle, action: .openApp(URL(filePath: "/System/Applications/TextEdit.app"))),
            row("TypeScript", source: .npm),
            row("Ruff", source: .pipx),
            row("Rust", source: .rustup),
            row(
                "Coding CLI",
                source: .codingTools,
                action: .command(argv: ["/test/update", "fail"], needsTerminal: false)
            ),
        ]
        let sources = UpdateSourceID.allCases.map {
            UpdatesPreviewSource(id: $0, rows: rows, fails: false)
        }
        let checked = Date().addingTimeInterval(-301)
        let store = UpdatesStore(sources: sources, now: { checked })
        await store.check()
        return UpdatesModel(store: store, runner: UpdatesPreviewRunner())
    }

    func queueSample() async throws -> UpdatesModel {
        let model = await sample()
        let failed = try #require(model.updates.first { $0.source == .codingTools })
        await model.run(failed)
        let running = try #require(model.updates.first { $0.source == .npm })
        let queued = model.updates.filter { $0.source == .pipx || $0.source == .rustup }
        model.queue.enqueue([running] + queued)
        for _ in 0 ..< 10000 where model.queue.lastOutputLine == nil { await Task.yield() }
        #expect(model.queue.lastOutputLine == "Installing dependencies…")
        return model
    }

    func panelSnapshot(dark: Bool, russian: Bool) async throws {
        let model = try await queueSample()
        defer {
            for update in model.queue.pending { model.queue.remove(id: update.id) }
            model.queue.cancelRunning()
        }
        AppLocalization.$override.withValue(russian ? .russian : .english) {
            snapshotUpdatesPanel(
                UpdatesPanel(model: model), name: "panel-\(russian ? "ru" : "en")", dark: dark,
                testName: "panel-dark-russian"
            )
        }
    }

    func headerSnapshot(dark: Bool, russian: Bool) async {
        let model = await sample()
        AppLocalization.$override.withValue(russian ? .russian : .english) {
            snapshotUpdatesPanel(
                UpdatesHeader(model: model).frame(width: 310).padding(16),
                name: "header-\(russian ? "ru" : "en")", dark: dark, testName: "header"
            )
        }
    }

    @Test(arguments: [false, true])
    func panel(dark: Bool) async throws { try await panelSnapshot(dark: dark, russian: false) }

    @Test(arguments: [false, true])
    func header(dark: Bool) async { await headerSnapshot(dark: dark, russian: false) }

    @Test(arguments: [false, true])
    func empty(dark: Bool) async { await empty(dark: dark, russian: false) }

    func empty(dark: Bool, russian: Bool) async {
        let model = await sample(empty: true)
        AppLocalization.$override.withValue(russian ? .russian : .english) {
            snapshotUpdatesPanel(UpdatesPanel(model: model), name: "empty-\(russian ? "ru" : "en")", dark: dark)
        }
    }

    @Test(arguments: [false, true])
    func hub(dark: Bool) async { await hub(dark: dark, russian: false) }

    func hub(dark: Bool, russian: Bool) async {
        let monitor = SystemMonitor()
        let fixture = await sample()
        // A tile uses the same content builder and layout as every other module.
        AppLocalization.$override.withValue(russian ? .russian : .english) {
            snapshotUpdatesPanel(
                HubTileBody(
                    setting: ModuleSettings(id: .updates, mode: .hubOnly, style: .figure),
                    content: .updates(count: fixture.count, checked: fixture.store.lastCheckDate),
                    monitor: monitor
                ).frame(width: 160),
                name: "hub-\(russian ? "ru" : "en")", dark: dark
            )
        }
    }

    @Test(arguments: [false, true])
    func menuBarStyles(dark: Bool) { menuBarStyles(dark: dark, russian: false) }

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
@Suite(
    .serialized,
    .enabled(if: AppLocalization.available.contains("ru")),
    .enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil)
)
struct UpdatesRussianSnapshotTests {
    @Test(arguments: [false, true])
    func panel(dark: Bool) async throws {
        try await UpdatesSnapshotTests().panelSnapshot(dark: dark, russian: true)
    }

    @Test(arguments: [false, true])
    func header(dark: Bool) async {
        await UpdatesSnapshotTests().headerSnapshot(dark: dark, russian: true)
    }

    @Test(arguments: [false, true])
    func empty(dark: Bool) async { await UpdatesSnapshotTests().empty(dark: dark, russian: true) }

    @Test(arguments: [false, true])
    func hub(dark: Bool) async { await UpdatesSnapshotTests().hub(dark: dark, russian: true) }

    @Test(arguments: [false, true])
    func menuBarStyles(dark: Bool) { UpdatesSnapshotTests().menuBarStyles(dark: dark, russian: true) }
}

@MainActor
struct UpdatesTextTests {
    @Test func queueStringsInEnglish() {
        AppLocalization.$override.withValue(.english) {
            #expect(UpdatesText.queued(2) == "In queue · 2")
            #expect(UpdatesText.progress(3, total: 7) == "Updating 3 of 7…")
            #expect(UpdatesText.terminal(4) == "Update in Terminal (4)")
            #expect(UpdatesText.manual(2) == "2 need to be opened manually")
        }
    }

    @Test(.enabled(if: AppLocalization.available.contains("ru")))
    func queueStringsInRussian() {
        AppLocalization.$override.withValue(.russian) {
            #expect(UpdatesText.queued(2) == "В очереди · 2")
            #expect(UpdatesText.progress(3, total: 7) == "Обновляется 3 из 7…")
            #expect(UpdatesText.terminal(4) == "Обновить в Терминале (4)")
            #expect(UpdatesText.manual(2) == "Открыть вручную: 2")
        }
    }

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
            #expect(UpdatesText
                .checked(date, now: date.addingTimeInterval(300)) == "Проверено 5\u{00A0}мин\u{00A0}назад")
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
