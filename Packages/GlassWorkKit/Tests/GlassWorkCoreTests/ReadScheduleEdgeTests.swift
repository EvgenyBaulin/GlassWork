import Foundation
@testable import GlassWorkCore
import Testing

struct ReadScheduleEdgeTests {
    private let now = Date(timeIntervalSince1970: 0)

    @Test func dueBoundaryIsInclusive() {
        let last = now.addingTimeInterval(-9.5)
        #expect(ReadSchedule.isDue(last: last, interval: 10, event: false, at: now))
        #expect(!ReadSchedule.isDue(last: last, interval: 10, event: false, at: now.addingTimeInterval(-0.001)))
        #expect(ReadSchedule.dueDate(last: now, pace: 0, now: now) == now.addingTimeInterval(-0.5))
    }

    @Test func clockRollbackAndEventsOverrideALargeInterval() {
        let future = now.addingTimeInterval(86400)
        #expect(ReadSchedule.isDue(last: future, interval: 1e12, event: false, at: now))
        #expect(ReadSchedule.eventDrivenDate(last: now, interval: 1e12, event: true, now: now) == now)
        #expect(ReadSchedule.eventDrivenDate(last: nil, interval: 1e12, event: false, now: now) == now)
    }

    @Test func dueDatesCompeteWithTicksAndClampAtBothEnds() {
        let due = now.addingTimeInterval(2)
        let plan = ReadPlan(everyTick: true, dates: [.distantFuture, due, due])
        let wake = ReadSchedule.nextWake(now: now, tickInterval: 3, plan: plan)
        #expect(abs(wake.timeIntervalSince(now) - 2.05) < 0.0001)
        #expect(ReadSchedule.nextWake(now: now, tickInterval: 60, plan: ReadPlan(everyTick: true))
            == now.addingTimeInterval(30))
        #expect(ReadSchedule.nextWake(now: now, tickInterval: 0.25, plan: ReadPlan(dates: [.distantPast]))
            == now.addingTimeInterval(0.25))
    }
}
