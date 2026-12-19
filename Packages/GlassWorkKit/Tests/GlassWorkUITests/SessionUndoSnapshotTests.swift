import Foundation
import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct SessionUndoSnapshotTests {
    @Test(arguments: [AppLanguage.english, .russian], [true, false])
    func restoredStates(language: AppLanguage, dark: Bool) {
        AppLocalization.$override.withValue(language) {
            let now = Date(timeIntervalSince1970: 1_800_000_000)
            var state = SessionState()
            state.everyday.keepAwake = true
            state.fans.mode = .max
            state.everyday.timers = [CountdownTimer(title: "", duration: 750, start: now)]
            state.everyday.stopwatch.accumulated = 83
            state.charging.isToppingUp = true
            let view = SessionUndoView(items: SessionRestoreSummary.items(state, now: now), seconds: 7)
                .fixedSize()
                .background(.regularMaterial, in: .rect(cornerRadius: 22))
                .padding(16)
            snapshotPanel(view, name: "session-undo-\(language.rawValue)", dark: dark)
        }
    }

    @Test func russianDeadlinesAndPausedTimer() {
        AppLocalization.$override.withValue(.russian) {
            let now = Date(timeIntervalSince1970: 1_800_000_000)
            var state = SessionState()
            state.everyday.keepAwake = true
            state.everyday.keepAwakeEnds = now.addingTimeInterval(3600)
            state.netGuard.pauseEnds = now.addingTimeInterval(600)
            var timer = CountdownTimer(title: "", duration: 750, start: now)
            timer.togglePause(at: now)
            state.everyday.timers = [timer]
            let items = SessionRestoreSummary.items(state, now: now)
            #expect(items[0].hasPrefix("Не засыпать до"))
            #expect(items[1].contains("пауза"))
            #expect(items[2].hasPrefix("Защита сети"))
        }
    }
}
