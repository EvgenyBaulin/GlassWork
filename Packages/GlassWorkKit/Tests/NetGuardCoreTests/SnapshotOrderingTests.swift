@testable import NetGuardCore
import Testing

struct SnapshotOrderingTests {
    @Test func bootAcceptsFirst() {
        var ordering = SnapshotOrdering()
        #expect(ordering.owner == 0)
        #expect(ordering.evaluate(revision: 0, connection: 1) == .adopt)
        #expect(ordering.owner == 1)
        var otherOrdering = SnapshotOrdering()
        #expect(otherOrdering.evaluate(revision: 42, connection: 7) == .adopt)
    }

    @Test func newerConnectionResetsBaseline() {
        var ordering = SnapshotOrdering()
        #expect(ordering.evaluate(revision: 50, connection: 1) == .adopt)
        // New app process restarts revisions at a lower number.
        #expect(ordering.evaluate(revision: 1, connection: 2) == .adopt)
        #expect(ordering.owner == 2)
        #expect(ordering.evaluate(revision: 2, connection: 2) == .adopt)
    }

    @Test func olderConnectionRejected() {
        var ordering = SnapshotOrdering()
        #expect(ordering.evaluate(revision: 1, connection: 2) == .adopt)
        #expect(ordering.evaluate(revision: 99, connection: 1) == .rejectOldConnection)
        #expect(ordering.owner == 2)
        // The rejection did not disturb ordering for the owner.
        #expect(ordering.evaluate(revision: 0, connection: 2) == .ignoreStale)
    }

    @Test func sameConnectionLowerRevisionIgnored() {
        var ordering = SnapshotOrdering()
        #expect(ordering.evaluate(revision: 5, connection: 1) == .adopt)
        #expect(ordering.evaluate(revision: 4, connection: 1) == .ignoreStale)
        #expect(ordering.evaluate(revision: 5, connection: 1) == .adopt)
        #expect(ordering.evaluate(revision: 6, connection: 1) == .adopt)
        #expect(ordering.evaluate(revision: 5, connection: 1) == .ignoreStale)
    }
}
