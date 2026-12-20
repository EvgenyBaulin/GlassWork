import Foundation
@testable import GlassWorkCore
import Testing

struct DockLaunchAnimationTests {
    private let path = "/Applications/Mail.app"
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func staysBouncingUntilReady() {
        var tracker = DockLaunchTracker()
        tracker.begin(path, isRunning: false, at: start)
        tracker.update(running: [], at: start.addingTimeInterval(0.6))
        #expect(tracker.launching == [path])
        tracker.update(running: [path], at: start.addingTimeInterval(1.2))
        #expect(tracker.launching.isEmpty)
    }

    @Test func activationStopsTheBounceBeforeLaunchFinishes() {
        var tracker = DockLaunchTracker()
        tracker.begin(path, isRunning: false, at: start)
        tracker.update(running: [], activated: [path], at: start.addingTimeInterval(0.6))
        #expect(tracker.launching.isEmpty)
    }

    @Test func timeoutReleasesTheAutoHideHold() {
        var tracker = DockLaunchTracker()
        tracker.begin(path, isRunning: false, at: start)
        tracker.update(running: [], at: start.addingTimeInterval(10))
        #expect(tracker.launching.isEmpty)
        #expect(!DockAutoHide.isRevealed(
            autoHides: true, wasRevealed: true, isOverDock: false, touchesEdge: false,
            isHeld: !tracker.launching.isEmpty
        ))
    }

    @Test func reduceMotionPulsesWithoutDisplacement() {
        let pose = DockLaunchPose(phase: 1, isActive: true, reduceMotion: true)
        #expect(pose.lift == 0)
        #expect(pose.opacity == 0.85)
        let normal = DockLaunchPose(phase: 1, isActive: true, reduceMotion: false)
        #expect(normal.lift == 1)
        #expect(normal.opacity == 1)
    }

    @Test(arguments: [false, true])
    func stoppingResetsThePose(reduceMotion: Bool) {
        let pose = DockLaunchPose(phase: 1, isActive: false, reduceMotion: reduceMotion)
        #expect(pose.lift == 0)
        #expect(pose.opacity == 1)
    }
}
