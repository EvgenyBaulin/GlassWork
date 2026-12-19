import GlassWorkCore
import Testing

struct PauseReasonsTests {
    @Test func startsRunning() {
        #expect(!PauseReasons().isPaused)
    }

    @Test func anyReasonPauses() {
        for reason: PauseReasons in [.sleeping, .displayAsleep, .locked, .sessionInactive] {
            #expect(reason.isPaused)
        }
    }

    @Test func wakingDoesNotResumeALockedScreen() {
        var reasons: PauseReasons = [.locked, .sleeping, .displayAsleep]
        reasons.remove(.sleeping)
        reasons.remove(.displayAsleep)
        #expect(reasons.isPaused)
        reasons.remove(.locked)
        #expect(!reasons.isPaused)
    }
}
