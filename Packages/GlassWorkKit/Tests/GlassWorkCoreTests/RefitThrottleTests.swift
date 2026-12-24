import Foundation
@testable import GlassWorkCore
import Testing

struct RefitThrottleTests {
    private let start = Date(timeIntervalSinceReferenceDate: 1000)

    @Test func theFirstRequestOnlyLetsTheMenuBarSettle() {
        var throttle = RefitThrottle()
        #expect(throttle.request(at: start) == 1)
    }

    /// Wake refits, a monitor connected a few seconds later must still be fitted once the gap is over.
    @Test func aRequestTooSoonIsPutOffToTheEndOfTheGap() {
        var throttle = RefitThrottle()
        _ = throttle.request(at: start)
        throttle.fired(at: start)
        #expect(throttle.request(at: start + 4) == 6)
    }

    @Test func onlyOneRefitWaits() {
        var throttle = RefitThrottle()
        _ = throttle.request(at: start)
        #expect(throttle.request(at: start + 0.5) == nil)
        throttle.fired(at: start + 1)
        #expect(throttle.request(at: start + 2) == 9)
        #expect(throttle.request(at: start + 3) == nil)
        #expect(throttle.request(at: start + 30) == nil)
    }

    @Test func afterTheGapItOnlySettlesAgain() {
        var throttle = RefitThrottle()
        _ = throttle.request(at: start)
        throttle.fired(at: start)
        #expect(throttle.request(at: start + 9.5) == 1)
        throttle.fired(at: start + 10.5)
        #expect(throttle.request(at: start + 60) == 1)
    }

    @Test func aClockSetBackDoesNotPutItOffForHours() {
        var throttle = RefitThrottle()
        _ = throttle.request(at: start)
        throttle.fired(at: start)
        #expect(throttle.request(at: start - 3600) == 10)
    }
}
