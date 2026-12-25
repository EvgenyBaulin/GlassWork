import Foundation
@testable import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

/// Tool names may appear only in this folder, so these snapshots live apart from the other widgets.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct AIUsageWidgetTests {
    private var sample: WidgetSnapshot {
        var snapshot = WidgetSnapshot(date: sampleNow)
        snapshot.aiUsage = AIUsageReading(
            tools: [
                AIToolUsage(
                    tool: .claudeCode,
                    windows: [
                        AIWindow(kind: .fiveHour, used: 0.43, resetsAt: sampleNow.addingTimeInterval(4920)),
                        AIWindow(kind: .week, used: 0.86, resetsAt: sampleNow.addingTimeInterval(320_000)),
                    ],
                    updatedAt: sampleNow.addingTimeInterval(-30)
                ),
                AIToolUsage(
                    tool: .codex,
                    windows: [
                        AIWindow(kind: .fiveHour, used: 0.12, resetsAt: sampleNow.addingTimeInterval(9900)),
                        AIWindow(kind: .week, used: 0.31, resetsAt: sampleNow.addingTimeInterval(400_000)),
                    ],
                    updatedAt: sampleNow.addingTimeInterval(-1500)
                ),
                AIToolUsage(tool: .geminiCLI),
            ],
            readAt: sampleNow
        )
        return snapshot
    }

    @Test func rendersEverySizeInBothAppearances() {
        for size in WidgetSize.allCases {
            for dark in [true, false] {
                widgetSnapshot(
                    WidgetFace(kind: .aiUsage, size: size, snapshot: sample, now: sampleNow),
                    size: size,
                    dark: dark,
                    named: "\(size.rawValue)-\(dark ? "dark" : "light")"
                )
            }
        }
    }

    @Test func limitReached() {
        var snapshot = WidgetSnapshot(date: sampleNow)
        snapshot.aiUsage = AIUsageReading(
            tools: [AIToolUsage(
                tool: .claudeCode,
                windows: [AIWindow(kind: .fiveHour, used: 1, resetsAt: sampleNow.addingTimeInterval(3000))]
            )],
            readAt: sampleNow
        )
        widgetSnapshot(
            WidgetFace(kind: .aiUsage, size: .small, snapshot: snapshot, now: sampleNow),
            size: .small,
            dark: true,
            named: "limit"
        )
    }

    @Test func waitsForItsFirstReading() {
        widgetSnapshot(
            WidgetFace(kind: .aiUsage, size: .small, snapshot: WidgetSnapshot(date: sampleNow), now: sampleNow),
            size: .small,
            dark: true,
            named: "waiting"
        )
    }

    @Test func noToolsFound() {
        var snapshot = WidgetSnapshot(date: sampleNow)
        snapshot.aiUsage = AIUsageReading(tools: [], readAt: sampleNow)
        widgetSnapshot(
            WidgetFace(kind: .aiUsage, size: .medium, snapshot: snapshot, now: sampleNow),
            size: .medium,
            dark: true,
            named: "empty"
        )
    }

    /// A tool that is found but not signed in, or cannot be read, is not listed: the widget shows its empty state.
    @Test(arguments: [true, false])
    func toolsWithoutASessionShowTheEmptyState(dark: Bool) {
        var snapshot = WidgetSnapshot(date: sampleNow)
        snapshot.aiUsage = AIUsageReading(
            tools: [AIToolUsage(tool: .geminiCLI), AIToolUsage(tool: .codex, isUnreadable: true)],
            readAt: sampleNow
        )
        widgetSnapshot(
            WidgetFace(kind: .aiUsage, size: .large, snapshot: snapshot, now: sampleNow),
            size: .large,
            dark: dark,
            named: "empty-not-signed-in-\(dark ? "dark" : "light")"
        )
    }

    /// One signed-in tool among tools that are not found: the lists close up around it.
    @Test(arguments: [WidgetSize.medium, .large, .extraLarge], [true, false])
    func oneSignedInTool(size: WidgetSize, dark: Bool) {
        var snapshot = WidgetSnapshot(date: sampleNow)
        snapshot.aiUsage = AIUsageReading(
            tools: [
                AIToolUsage(tool: .geminiCLI),
                AIToolUsage(
                    tool: .codex,
                    windows: [
                        AIWindow(kind: .fiveHour, used: 0.12, resetsAt: sampleNow.addingTimeInterval(9900)),
                        AIWindow(kind: .week, used: 0.31, resetsAt: sampleNow.addingTimeInterval(400_000)),
                    ],
                    updatedAt: sampleNow.addingTimeInterval(-1500)
                ),
            ],
            readAt: sampleNow
        )
        widgetSnapshot(
            WidgetFace(kind: .aiUsage, size: size, snapshot: snapshot, now: sampleNow),
            size: size,
            dark: dark,
            named: "one-\(size.rawValue)-\(dark ? "dark" : "light")"
        )
    }

    private func context(_ size: WidgetSize, _ snapshot: WidgetSnapshot) -> TimeContext {
        TimeContext(size: size, snapshot: snapshot, now: sampleNow, showsSeconds: true)
    }

    /// The chosen tool leads the widget, whatever its place in the reading.
    @Test(arguments: [WidgetSize.small, .medium], [true, false])
    func aChosenToolLeads(size: WidgetSize, dark: Bool) {
        var snapshot = sample
        snapshot.aiUsage = snapshot.aiUsage?.choosingWidgetTool(.codex)
        widgetSnapshot(
            WidgetFace(kind: .aiUsage, size: size, snapshot: snapshot, now: sampleNow),
            size: size,
            dark: dark,
            named: "chosen-\(size.rawValue)-\(dark ? "dark" : "light")"
        )
    }

    /// The chosen tool has gone: the small widget says so, the larger ones add a line above the others.
    @Test(arguments: WidgetSize.allCases, [true, false])
    func aChosenToolThatHasGone(size: WidgetSize, dark: Bool) {
        var snapshot = sample
        snapshot.aiUsage = snapshot.aiUsage?.choosingWidgetTool(.droid)
        widgetSnapshot(
            WidgetFace(kind: .aiUsage, size: size, snapshot: snapshot, now: sampleNow),
            size: size,
            dark: dark,
            named: "gone-\(size.rawValue)-\(dark ? "dark" : "light")"
        )
    }

    @Test(arguments: [true, false])
    func aChosenToolThatIsNotSignedIn(dark: Bool) {
        var snapshot = sample
        snapshot.aiUsage = snapshot.aiUsage?.choosingWidgetTool(.geminiCLI)
        widgetSnapshot(
            WidgetFace(kind: .aiUsage, size: .small, snapshot: snapshot, now: sampleNow),
            size: .small,
            dark: dark,
            named: "not-signed-in-\(dark ? "dark" : "light")"
        )
    }

    /// Hovering a limit bar shows its breakdown through the shared tooltip. The small widget's bar sits near its
    /// bottom edge and the tooltip hangs below the cursor, so the small one is drawn on a taller canvas.
    @Test(arguments: WidgetSize.allCases, [true, false])
    func hoveringALimitBar(size: WidgetSize, dark: Bool) {
        let widget = AIUsageWidget(
            context: context(size, sample),
            initialHover: (tool: .claudeCode, kind: size == .small ? .week : .fiveHour)
        )
        widgetSnapshot(
            widget.frame(
                width: size == .small ? 138 : nil,
                height: size == .small ? 138 : nil,
                alignment: .topLeading
            ),
            size: size == .small ? .large : size,
            dark: dark,
            named: "hover-\(size.rawValue)-\(dark ? "dark" : "light")"
        )
    }
}
