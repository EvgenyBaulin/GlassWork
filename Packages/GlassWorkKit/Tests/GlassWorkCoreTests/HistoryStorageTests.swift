import Foundation
@testable import GlassWorkCore
import Testing

struct HistoryStorageTests {
    @Test func emptyAndSparseHistoriesDoNotReserveTheFullDay() {
        var history = History<Double>(capacity: 720)
        #expect(history.storage.capacity == 0)
        history.append(42, at: .distantPast)
        #expect(history.storage.capacity < history.capacity)
        #expect(history.latest?.value == 42)
    }

    @Test func readsRespectTheRingAndTheCutoffWithoutChangingStorage() {
        var history = History<Double>(capacity: 3)
        #expect(history.latest == nil)
        #expect(history.points(since: .distantPast).isEmpty)
        for index in 0 ..< 8 {
            history.append(Double(index), at: Date(timeIntervalSince1970: Double(index)))
        }
        let saved = history
        #expect(history.points.map(\.value) == [5, 6, 7])
        #expect(history.points(since: Date(timeIntervalSince1970: 6)).map(\.value) == [6, 7])
        #expect(history.points(since: .distantFuture).isEmpty)
        #expect(history.latest?.value == 7)
        history.append(8, at: Date(timeIntervalSince1970: 8))
        #expect(saved.points.map(\.value) == [5, 6, 7])
        #expect(history.points.map(\.value) == [6, 7, 8])
        #expect(history.storage.count == history.capacity)
    }

    @Test(arguments: [120, 360, 720])
    func growthStopsAtTheTierCapacity(capacity: Int) {
        var history = History<Double>(capacity: capacity)
        for index in 0 ..< capacity * 2 {
            history.append(Double(index), at: Date(timeIntervalSince1970: Double(index)))
        }
        #expect(history.count == capacity)
        // Compare with a single reservation to account for the allocator's size classes.
        var reserved: [History<Double>.Point] = []
        reserved.reserveCapacity(capacity)
        #expect(history.storage.capacity == reserved.capacity)
        #expect(history.latest?.value == Double(capacity * 2 - 1))
    }
}
