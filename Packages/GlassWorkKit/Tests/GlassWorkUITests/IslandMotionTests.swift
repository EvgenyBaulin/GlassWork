import Foundation
@testable import GlassWorkUI
import SwiftUI
import Testing

struct IslandMotionTests {
    @Test func contentDisappearsBeforeTheOutlineFinishes() {
        #expect(IslandMotion.contentOpacity(progress: 1) == 1)
        #expect(abs(IslandMotion.contentOpacity(progress: 0.8) - 0.5) < 0.0001)
        for progress in [0.6, 0.4, 0.2, 0, -0.02] {
            #expect(IslandMotion.contentOpacity(progress: progress) == 0)
        }
        #expect(IslandMotion.contentOpacity(progress: 1.02) == 1)
    }

    @Test func reduceMotionChoosesACrossFadeInsteadOfTheSharedSpring() {
        #expect(IslandMotion.animation(reduceMotion: true) == .easeInOut(duration: 0.12))
        #expect(IslandMotion.animation(reduceMotion: false) == .spring(response: 0.42, dampingFraction: 0.86))
    }

    @Test func stoppedClockHasOneEntryAndNoIdleWakeups() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let entries = IslandTimelineSchedule(isActive: false).entries(from: start, mode: .normal)
        #expect(Array(entries) == [start])
    }

    @Test func activeClockKeepsOneSecondCadenceWhenReopened() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        for isActive in [true, false, true] {
            let entries = IslandTimelineSchedule(isActive: isActive).entries(from: start, mode: .normal)
            let expected = isActive ? [start, start.addingTimeInterval(1), start.addingTimeInterval(2)] : [start]
            #expect(Array(entries.prefix(3)) == expected)
        }
    }
}
