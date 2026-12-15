import Foundation
import GlassWorkCore
import Testing

struct AIToolStatusTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func window() -> AIWindow {
        AIWindow(kind: .fiveHour, used: 0.4, resetsAt: now.addingTimeInterval(3600))
    }

    @Test(arguments: [
        (AIToolStatus.signedIn, true),
        (.notSignedIn, false),
        (.unreadable, false),
        (.notFound, false),
        (.switchedOff, false),
    ])
    func onlySignedInToolsAreShown(status: AIToolStatus, isShown: Bool) {
        #expect(status.isShownOutsideSettings == isShown)
    }

    @Test func statusFollowsWhatTheToolHas() {
        #expect(AIToolUsage(tool: .claudeCode, windows: [window()]).status == .signedIn)
        #expect(AIToolUsage(tool: .copilotCLI, spend: AISpend(
            today: AISpendTotals(aiCredits: 1),
            last7Days: AISpendTotals(aiCredits: 1),
            month: AISpendTotals(aiCredits: 1)
        )).status == .signedIn)
        #expect(AIToolUsage(tool: .geminiCLI).status == .notSignedIn)
        #expect(AIToolUsage(tool: .codex, isUnreadable: true).status == .unreadable)
    }

    @Test func aReadingListsOnlySignedInTools() {
        let reading = AIUsageReading(
            tools: [
                AIToolUsage(tool: .claudeCode, windows: [window()]),
                AIToolUsage(tool: .geminiCLI),
                AIToolUsage(tool: .codex, isUnreadable: true),
            ],
            readAt: now
        )

        #expect(reading.shownTools.map(\.tool) == [.claudeCode])
        #expect(reading.shown.tools.map(\.tool) == [.claudeCode])
        #expect(reading.status(of: .claudeCode) == .signedIn)
        #expect(reading.status(of: .geminiCLI) == .notSignedIn)
        #expect(reading.status(of: .codex) == .unreadable)
        #expect(reading.status(of: .droid) == .notFound)
    }

    @Test func aSwitchedOffToolIsNotFoundNorShown() {
        let reading = AIUsageReading(tools: [AIToolUsage(tool: .claudeCode, windows: [window()])], readAt: now)
            .excluding([.codex])

        #expect(reading.status(of: .codex) == .switchedOff)
        #expect(reading.shown.tools.map(\.tool) == [.claudeCode])
    }

    @Test func aSignedInToolWhoseRefreshFailedStaysShown() {
        let known = AIUsageReading(tools: [AIToolUsage(tool: .claudeCode, windows: [window()])], readAt: now)
        let failed = AIUsageReading(tools: [AIToolUsage(tool: .claudeCode, isUnreadable: true)], readAt: now)
            .keepingKnown(from: known)

        #expect(failed.status(of: .claudeCode) == .signedIn)
        #expect(failed.shownTools.map(\.tool) == [.claudeCode])
    }

    @Test func nothingIsShownWhenNoToolQualifies() {
        let reading = AIUsageReading(tools: [AIToolUsage(tool: .geminiCLI)], readAt: now)

        #expect(reading.shownTools.isEmpty)
    }
}
