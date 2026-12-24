import Foundation
import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

private let now = Date(timeIntervalSince1970: 1_800_000_000)

private func usage(_ tool: AITool, _ used: Double) -> AIToolUsage {
    AIToolUsage(
        tool: tool,
        windows: [AIWindow(kind: .fiveHour, used: used, resetsAt: now.addingTimeInterval(3600))],
        updatedAt: now.addingTimeInterval(-60)
    )
}

private var sample: AIUsageReading {
    AIUsageReading(tools: [usage(.claudeCode, 0.43), usage(.codex, 0.12)], readAt: now.addingTimeInterval(-120))
}

@MainActor
struct AIUsageToolChoiceTests {
    private let window = [AIUsageOption.window: AIUsageWindowChoice.highest.rawValue]

    @Test func highestIsTheDefault() {
        let item = ItemContent.aiUsage(sample, at: now, options: window)

        #expect(item.figure == "43%")
    }

    @Test func aChosenToolFeedsTheMenuBar() {
        let options = window.merging([AIUsageOption.menuBarTool: AITool.codex.rawValue]) { $1 }
        let item = ItemContent.aiUsage(sample, at: now, options: options)

        #expect(item.figure == "12%")
        #expect(item.detail?.hasPrefix(AITool.codex.title) == true)
    }

    @Test func aChosenToolThatIsNotThereShowsADash() {
        let options = [AIUsageOption.menuBarTool: AITool.droid.rawValue]

        #expect(ItemContent.aiUsage(sample, at: now, options: options).figure == "—")
    }

    @Test func everyToolHasACheckboxAndAChoice() {
        let rows = ModuleOptionSpec.usageRows
        let keys = Set(rows.map(\.key))

        #expect(keys.contains(AIUsageOption.menuBarTool))
        for tool in AITool.allCases {
            #expect(keys.contains(AIUsageOption.enabledKey(tool)))
        }
        guard case let .choice(choices) = rows.first(where: { $0.key == AIUsageOption.menuBarTool })?.kind else {
            Issue.record("the menu bar tool is not a choice")
            return
        }
        #expect(choices.first?.value == AIUsageOption.highestTool)
        #expect(choices.count == AITool.allCases.count + 1)
    }

    @Test func aToolToggleWritesAndRemovesItsOption() {
        var settings = AppSettings()
        let row = ModuleOptionSpec.usageRows.first { $0.key == AIUsageOption.enabledKey(.codex) }

        row?.write(&settings, "false")
        #expect(AIUsageOption.disabledTools(settings.module(.aiUsage)?.options ?? [:]) == [.codex])
        row?.write(&settings, "true")
        let remaining = AIUsageOption.disabledTools(settings.module(.aiUsage)?.options ?? [:])
        #expect(remaining.isEmpty)
    }
}

/// Pixel snapshots depend on the exact macOS and Xcode version, so they run locally only.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct AIUsageSettingsSnapshotTests {
    /// The module's page with what only the app has: a settings store and the statuses of the tools.
    @Test(arguments: [true, false])
    func settingsRows(dark: Bool) {
        let folder = FileManager.default.temporaryDirectory.appending(path: "GlassWorkRows-\(UUID().uuidString)")
        let store = SettingsStore(file: SettingsFile(url: folder.appending(path: "settings.json")))
        let reading = AIUsageReading(tools: [usage(.claudeCode, 0.43), usage(.codex, 0.7)], readAt: now)
        let view = AIUsageSettingsContent(values: .constant([:]), store: store, reading: reading)
            .padding(24)
            .frame(width: 620)
            .fixedSize(horizontal: false, vertical: true)
        snapshotPanel(view, name: "ai-usage-settings", dark: dark)
    }

    /// Every supported tool with its status: signed in, found but not signed in, unreadable, not found, switched off.
    @Test(arguments: [true, false])
    func toolStatusList(dark: Bool) {
        let reading = AIUsageReading(
            tools: [
                usage(.claudeCode, 0.43),
                AIToolUsage(tool: .codex, isUnreadable: true),
                AIToolUsage(tool: .geminiCLI),
            ],
            readAt: now
        )
        .excluding([.droid])
        let view = AIToolStatusSection(reading: reading)
            .padding(24)
            .frame(width: 620)
        snapshotPanel(view, name: "ai-usage-tool-status", dark: dark)
    }

    @Test(arguments: [true, false])
    func emptyWithScanButton(dark: Bool) {
        let reading = AIUsageReading(tools: [], readAt: now)
        snapshotPanel(AIUsagePanel(reading: reading, refreshMinutes: 5, now: now), name: "ai-usage-scan", dark: dark)
    }

    @Test(arguments: [true, false])
    func updatingFooter(dark: Bool) {
        snapshotPanel(
            AIUsagePanel(reading: sample, refreshMinutes: 5, now: now, isUpdating: true),
            name: "ai-usage-updating",
            dark: dark
        )
    }
}
