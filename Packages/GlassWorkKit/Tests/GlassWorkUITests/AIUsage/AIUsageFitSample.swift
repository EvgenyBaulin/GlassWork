import Foundation
@testable import GlassWorkCore

/// A snapshot with two tools filled in and one with no reading, for the fit guard in the widget tests.
func aiUsageFitSample(at now: Date) -> WidgetSnapshot {
    var snapshot = WidgetSnapshot(date: now)
    snapshot.aiUsage = AIUsageReading(
        tools: [
            AIToolUsage(
                tool: .claudeCode,
                windows: [
                    AIWindow(kind: .fiveHour, used: 0.43, resetsAt: now.addingTimeInterval(4920)),
                    AIWindow(kind: .week, used: 0.86, resetsAt: now.addingTimeInterval(320_000)),
                ],
                updatedAt: now.addingTimeInterval(-30)
            ),
            AIToolUsage(
                tool: .codex,
                windows: [
                    AIWindow(kind: .fiveHour, used: 0.12, resetsAt: now.addingTimeInterval(9900)),
                    AIWindow(kind: .week, used: 0.31, resetsAt: now.addingTimeInterval(400_000)),
                ],
                updatedAt: now.addingTimeInterval(-1500)
            ),
            AIToolUsage(tool: .geminiCLI),
        ],
        readAt: now
    )
    return snapshot
}
