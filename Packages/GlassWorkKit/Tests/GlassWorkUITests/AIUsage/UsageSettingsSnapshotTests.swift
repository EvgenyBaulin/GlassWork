import AppKit
import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

@MainActor
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct UsageSettingsSnapshotTests {
    func settings(dark: Bool, russian: Bool) {
        AppLocalization.$override.withValue(russian ? .russian : .english) {
            snapshotPanel(
                AIUsageSettingsContent(values: .constant([
                    "widgetWindow": "week",
                    "toolOrder": "codex\nclaudeCode",
                    "enabled.geminiCLI": "false",
                ]), showsAdvanced: true)
                    .padding(24).frame(width: 720)
                    .environment(\.locale, Locale(identifier: russian ? "ru_RU" : "en_US")),
                name: russian ? "ru" : "en", dark: dark, testName: "settings"
            )
        }
    }

    @Test(arguments: [true, false])
    func englishSettings(dark: Bool) { settings(dark: dark, russian: false) }

    @Test(arguments: [true, false])
    func configuredWidget(dark: Bool) {
        var snapshot = WidgetSnapshot(date: sampleNow)
        snapshot.aiUsage = AIUsageReading(tools: [
            AIToolUsage(
                tool: .claudeCode,
                windows: [.init(kind: .fiveHour, used: 0.3, resetsAt: sampleNow.addingTimeInterval(3600))]
            ),
            AIToolUsage(
                tool: .codex,
                windows: [.init(kind: .week, used: 0.7, resetsAt: sampleNow.addingTimeInterval(86400))]
            ),
        ], readAt: sampleNow)
        var selection = WidgetInstanceSelection()
        selection.usageToolIDs = ["codex"]
        selection.usageWindow = "week"
        widgetSnapshot(
            WidgetFace(
                kind: .aiUsage,
                size: .large,
                snapshot: selection.project(snapshot, at: sampleNow),
                now: sampleNow
            ),
            size: .large, dark: dark, named: dark ? "week-dark" : "week-light", testName: "configuredWidget"
        )
    }
}

@MainActor
@Suite(
    .serialized,
    .enabled(if: AppLocalization.available.contains("ru")),
    .enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil)
)
struct UsageSettingsRussianSnapshotTests {
    @Test(arguments: [true, false])
    func settings(dark: Bool) { UsageSettingsSnapshotTests().settings(dark: dark, russian: true) }
}
