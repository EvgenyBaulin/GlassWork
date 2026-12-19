import Foundation
import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

private let now = Date(timeIntervalSince1970: 1_800_000_000)

private func window(_ used: Double, resetsIn seconds: TimeInterval, kind: AIWindow.Kind = .fiveHour) -> AIWindow {
    AIWindow(kind: kind, used: used, resetsAt: now.addingTimeInterval(seconds))
}

private var sample: AIUsageReading {
    AIUsageReading(
        tools: [
            AIToolUsage(
                tool: .claudeCode,
                windows: [window(0.43, resetsIn: 8040), window(0.92, resetsIn: 260_000, kind: .week)],
                updatedAt: now.addingTimeInterval(-40)
            ),
            AIToolUsage(
                tool: .codex,
                windows: [window(0.12, resetsIn: 13200), window(0.31, resetsIn: 180_000, kind: .week)],
                updatedAt: now.addingTimeInterval(-1500)
            ),
            AIToolUsage(tool: .geminiCLI),
        ],
        readAt: now.addingTimeInterval(-120)
    )
}

/// Pixel snapshots depend on the exact macOS and Xcode version, so they run locally only.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct AIUsagePanelSnapshotTests {
    @Test(arguments: [true, false])
    func panel(dark: Bool) {
        snapshotPanel(AIUsagePanel(reading: sample, refreshMinutes: 5, now: now), name: "ai-usage", dark: dark)
    }

    @Test func noToolsFound() {
        let reading = AIUsageReading(tools: [], readAt: now)
        snapshotPanel(AIUsagePanel(reading: reading, refreshMinutes: 5, now: now), name: "ai-usage-none")
    }

    /// A tool with no limits of its own still shows what this Mac's sessions spent.
    @Test(arguments: [true, false])
    func spendWithoutLimits(dark: Bool) {
        var copilot = AIToolUsage(tool: .copilotCLI, updatedAt: now.addingTimeInterval(-300))
        copilot.spend = AISpend(
            today: AISpendTotals(aiCredits: 12.4),
            last7Days: AISpendTotals(aiCredits: 48),
            month: AISpendTotals(aiCredits: 86.5)
        )
        let reading = AIUsageReading(tools: [sample.tools[0], copilot], readAt: now)
        snapshotPanel(AIUsagePanel(reading: reading, refreshMinutes: 5, now: now), name: "ai-usage-spend", dark: dark)
    }

    /// A plan's monthly limit sits above the spend, and its reset weeks away shows as a date.
    @Test(arguments: [true, false])
    func monthlyLimitWithSpend(dark: Bool) {
        let copilot = AIToolUsage(
            tool: .copilotCLI,
            windows: [AIWindow(kind: .month, used: 0.19, resetsAt: now.addingTimeInterval(15 * 86400))],
            updatedAt: now.addingTimeInterval(-60),
            source: .tool,
            spend: AISpend(
                today: AISpendTotals(aiCredits: 12.4),
                last7Days: AISpendTotals(aiCredits: 48),
                month: AISpendTotals(aiCredits: 86.5)
            )
        )
        let reading = AIUsageReading(tools: [copilot], readAt: now)
        snapshotPanel(AIUsagePanel(reading: reading, refreshMinutes: 5, now: now), name: "ai-usage-month", dark: dark)
    }

    /// Tools that are found but unreadable or not signed in are not listed: the panel shows its empty state.
    @Test func noSignedInTools() {
        let reading = AIUsageReading(
            tools: [AIToolUsage(tool: .codex, isUnreadable: true), AIToolUsage(tool: .geminiCLI)],
            readAt: now
        )
        snapshotPanel(AIUsagePanel(reading: reading, refreshMinutes: 5, now: now), name: "ai-usage-not-signed-in")
    }

    /// Found tools with nothing in either window yet are named in the empty state.
    @Test(arguments: [true, false])
    func noUsageYet(dark: Bool) {
        let reading = AIUsageReading(tools: [AIToolUsage(tool: .claudeCode)], readAt: now)
        snapshotPanel(AIUsagePanel(reading: reading, refreshMinutes: 5, now: now), name: "ai-usage-empty", dark: dark)
    }

    /// A tool that was found but has no data is not a row: the signed-in ones close up without it.
    @Test func hidesToolsWithoutData() {
        #expect(sample.shownTools.map(\.tool) == [.claudeCode, .codex])
    }
}

@MainActor
struct AIUsageItemTests {
    @Test func showsTheHighestShare() {
        let reading = AIUsageReading(
            tools: [AIToolUsage(tool: .claudeCode, windows: [window(0.43, resetsIn: 60)])],
            readAt: now
        )
        let item = ItemContent.aiUsage(reading, at: now)

        #expect(item.figure == "43%")
        #expect(item.alert == nil)
        #expect(item.glyph == .ring(0.43))
        #expect(item.detail?.hasPrefix("Claude Code 43%") == true)
    }

    @Test(arguments: [(0.89, false), (0.9, true), (0.97, true)])
    func turnsOrangeAtNinetyPercent(share: Double, isOrange: Bool) {
        let reading = AIUsageReading(
            tools: [AIToolUsage(tool: .codex, windows: [window(share, resetsIn: 60)])],
            readAt: now
        )
        #expect((ItemContent.aiUsage(reading, at: now).alert == Palette.orange) == isOrange)
    }

    @Test func aWindowThatHasResetIsNotAnAlert() {
        let reading = AIUsageReading(
            tools: [AIToolUsage(tool: .codex, windows: [window(0.97, resetsIn: -60)])],
            readAt: now
        )
        let item = ItemContent.aiUsage(reading, at: now)

        #expect(item.figure == "0%")
        #expect(item.alert == nil)
    }

    @Test func bothWindowsShowOnTwoLines() {
        let reading = AIUsageReading(
            tools: [AIToolUsage(tool: .claudeCode, windows: [
                window(0.42, resetsIn: 60),
                window(0.17, resetsIn: 3600, kind: .week),
            ])],
            readAt: now
        )
        let item = ItemContent.aiUsage(reading, at: now)

        #expect(item.figure == "5h 42%")
        #expect(item.secondLine == "wk 17%")
        #expect(item.glyph == .ring(0.42))
        #expect(item.alert == nil)
    }

    @Test func bothWindowsTurnOrangeWhenEitherIsHigh() {
        let reading = AIUsageReading(
            tools: [AIToolUsage(tool: .codex, windows: [
                window(0.2, resetsIn: 60),
                window(0.95, resetsIn: 3600, kind: .week),
            ])],
            readAt: now
        )
        #expect(ItemContent.aiUsage(reading, at: now).alert == Palette.orange)
    }

    @Test func aToolWithOneWindowStaysOnOneLine() {
        let reading = AIUsageReading(
            tools: [AIToolUsage(tool: .codex, windows: [window(0.3, resetsIn: 60, kind: .week)])],
            readAt: now
        )
        let item = ItemContent.aiUsage(reading, at: now)

        #expect(item.figure == "30%")
        #expect(item.secondLine == nil)
    }

    @Test func theOldChoicesStillShowOneWindow() {
        let reading = AIUsageReading(
            tools: [AIToolUsage(tool: .claudeCode, windows: [
                window(0.42, resetsIn: 60),
                window(0.17, resetsIn: 3600, kind: .week),
            ])],
            readAt: now
        )
        let item = ItemContent.aiUsage(reading, at: now, options: [AIUsageOption.window: "week"])

        #expect(item.figure == "17%")
        #expect(item.secondLine == nil)
    }

    @Test func noUsageIsFaint() {
        let item = ItemContent.aiUsage(AIUsageReading(tools: [], readAt: now), at: now)

        #expect(item.figure == "—")
        #expect(item.isDimmed)
    }
}

@MainActor
struct AIUsageMenuBarHidingTests {
    @Test func aToolWithoutDataIsNotTheMenuBarValue() {
        let reading = AIUsageReading(tools: [AIToolUsage(tool: .geminiCLI)], readAt: now)
        let item = ItemContent.aiUsage(reading, at: now)

        #expect(item.figure == "—")
        #expect(item.isDimmed)
    }
}
