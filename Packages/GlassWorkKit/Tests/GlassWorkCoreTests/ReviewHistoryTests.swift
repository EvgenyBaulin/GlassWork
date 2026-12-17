import Foundation
@testable import GlassWorkCore
import Testing

@MainActor
struct ReviewHistoryTests {
    private let now = Date(timeIntervalSince1970: 1_793_620_800)

    private func calendar(_ zone: String = "UTC") -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar
    }

    @Test func countsSubmissionDaysWithZeroesAndDeduplicates() throws {
        let page = try #require(ReviewHistory.page(fixture("github-reviewed.json")))
        let days = ReviewHistory.days(page.reviews, at: now, calendar: calendar())
        #expect(days.count == 7)
        #expect(days.map(\.count) == [1, 0, 0, 0, 0, 1, 2])
        #expect(page.nextCursor == nil)
    }

    @Test func localMidnightChangesTheBucket() throws {
        let page = try #require(ReviewHistory.page(fixture("github-reviewed.json")))
        let days = ReviewHistory.days(page.reviews, at: now, calendar: calendar("Europe/Moscow"))
        #expect(days.map(\.count) == [2, 0, 0, 0, 0, 0, 3])
    }

    @Test func calendarWeekIncludesTheClockChange() throws {
        let days = ReviewHistory.days([], at: now, calendar: calendar("America/New_York"))
        #expect(days.count == 7)
        #expect(days.map(\.count) == Array(repeating: 0, count: 7))
        #expect(try days.last?.date.timeIntervalSince(#require(days.first?.date)) == 6 * 86400 + 3600)
    }

    @Test func badAndPartialAnswersAreNotAnEmptyWeek() {
        #expect(ReviewHistory.page(Data("{}".utf8)) == nil)
        #expect(ReviewHistory.page(Data(#"{"data":null,"errors":[{"message":"Denied"}]}"#.utf8)) == nil)
    }

    @Test func paginatesAndCopiesHistoryIntoSnapshots() async throws {
        let json = try textFixture("github-reviewed.json")
        let next = json.replacingOccurrences(of: "\"hasNextPage\": false", with: "\"hasNextPage\": true")
        let runner = FakeRunner { _, arguments in
            let history = arguments.contains("query=\(ReviewHistory.query)")
            let output = history ? (arguments.contains("after=end") ? json : next) : "[]"
            return ProcessOutput(status: 0, stdout: output, stderr: "")
        }
        let store = ActivityStore(
            store: SnapshotStore(directory: temporaryFolder()), runner: runner, locateGH: { "/mock/gh" }
        )
        await store.refreshGitHub(at: now)
        #expect(store.reviewedDays?.count == 7)
        let page = try #require(ReviewHistory.page(Data(json.utf8)))
        #expect(store.reviewedDays == ReviewHistory.days(page.reviews, at: now))
        let calls = runner.calls.filter { $0.contains("query=\(ReviewHistory.query)") }
        #expect(calls.count == 2)
        #expect(calls.last?.contains("after=end") == true)
        var snapshot = WidgetSnapshot(date: now)
        snapshot.copyLists(from: store)
        #expect(snapshot.reviewedDays == store.reviewedDays)
    }

    @Test func aFailedRefreshKeepsThePreviousHistory() async throws {
        let json = try textFixture("github-reviewed.json")
        let end = "to=\(now.ISO8601Format())"
        let runner = FakeRunner { _, arguments in
            let history = arguments.contains("query=\(ReviewHistory.query)")
            let failed = history && !arguments.contains(end)
            return ProcessOutput(status: failed ? 1 : 0, stdout: history ? json : "[]", stderr: "")
        }
        let store = ActivityStore(
            store: SnapshotStore(directory: temporaryFolder()), runner: runner, locateGH: { "/mock/gh" }
        )
        await store.refreshGitHub(at: now)
        let previous = store.reviewedDays
        #expect(previous != nil)
        await store.refreshGitHub(at: now.addingTimeInterval(60))
        #expect(store.reviewedDays == previous)
    }

    @Test func olderSnapshotsDecodeWithoutNewFields() throws {
        let original = WidgetSnapshot(date: now)
        let data = try JSONEncoder().encode(original)
        let restored = try JSONDecoder().decode(WidgetSnapshot.self, from: data)
        #expect(restored.reviewedDays == nil)
        #expect(restored.dockerInventory == nil)
    }

    @Test func snapshotRoundTripKeepsTheDailyCounts() throws {
        let page = try #require(ReviewHistory.page(fixture("github-reviewed.json")))
        var snapshot = WidgetSnapshot(date: now)
        snapshot.reviewedDays = ReviewHistory.days(page.reviews, at: now, calendar: calendar())
        let data = try JSONEncoder().encode(snapshot)
        #expect(try JSONDecoder().decode(WidgetSnapshot.self, from: data).reviewedDays == snapshot.reviewedDays)
    }

    @Test func aRepeatedCursorDiscardsTheIncompleteWeek() async throws {
        let json = try textFixture("github-reviewed.json")
            .replacingOccurrences(of: "\"hasNextPage\": false", with: "\"hasNextPage\": true")
        let runner = FakeRunner { _, _ in ProcessOutput(status: 0, stdout: json, stderr: "") }
        #expect(await ReviewHistoryCollector(runner: runner).read(tool: "/mock/gh", at: now) == nil)
        #expect(runner.calls.count == 2)
    }
}
