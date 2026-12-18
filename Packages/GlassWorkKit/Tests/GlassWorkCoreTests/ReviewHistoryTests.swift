import Foundation
@testable import GlassWorkCore
import Testing

@MainActor
struct ReviewHistoryTests {
    private let now = Date(timeIntervalSince1970: 1_793_707_200)

    private func calendar(_ zone: String = "UTC") -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar
    }

    @Test func countsSubmissionDaysWithZeroesAndDeduplicates() throws {
        let page = try #require(ReviewHistory.page(fixture("github-reviewed.json")))
        let days = ReviewHistory.days(page.reviews, at: now, calendar: calendar())
        #expect(days.count == 7)
        #expect(days.map(\.count) == [1, 0, 0, 0, 1, 1, 1])
    }

    @Test func twoReviewsOfOnePullRequestCountOnMondayAndTuesday() throws {
        let page = try #require(ReviewHistory.page(fixture("github-reviewed.json")))
        let reviews = page.reviews.filter { ["R1", "R2"].contains($0.id) }
        let days = ReviewHistory.days(reviews, at: now, calendar: calendar())
        #expect(days.map(\.count) == [0, 0, 0, 0, 0, 1, 1])
    }

    @Test func pendingOtherAuthorsAndMissingSubmissionDatesAreIgnored() throws {
        let page = try #require(ReviewHistory.page(fixture("github-reviewed.json")))
        let reviews = page.reviews.filter { ["R6", "R8", "R9", "R10"].contains($0.id) }
        #expect(ReviewHistory.days(reviews, at: now, calendar: calendar()).map(\.count) == Array(
            repeating: 0,
            count: 7
        ))
    }

    @Test func submissionsBeforeTheWindowAndAfterNowAreDropped() throws {
        let page = try #require(ReviewHistory.page(fixture("github-reviewed.json")))
        let reviews = page.reviews.filter { ["R4", "R5", "R7"].contains($0.id) }
        #expect(ReviewHistory.days(reviews, at: now, calendar: calendar()).map(\.count) == [1, 0, 0, 0, 0, 0, 0])
    }

    @Test func localMidnightChangesTheBucket() throws {
        let page = try #require(ReviewHistory.page(fixture("github-reviewed.json")))
        let days = ReviewHistory.days(page.reviews, at: now, calendar: calendar("Europe/Moscow"))
        #expect(days.map(\.count) == [2, 0, 0, 0, 0, 2, 1])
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

    @Test func oneGraphQLCallUsesTheLocalWindowAndIndividualReviews() async throws {
        let json = try textFixture("github-reviewed.json")
        let runner = FakeRunner { _, _ in ProcessOutput(status: 0, stdout: json, stderr: "") }
        let days = await ReviewHistoryCollector(runner: runner).read(
            tool: "/mock/gh", at: now, calendar: calendar("Europe/Moscow")
        )
        #expect(days?.map(\.count) == [2, 0, 0, 0, 0, 2, 1])
        #expect(runner.calls == [[
            "/mock/gh", "api", "graphql", "-f", "query=\(ReviewHistory.query)",
            "-f", "search=is:pr reviewed-by:@me updated:>=2026-10-27T21:00:00Z",
        ]])
        #expect(ReviewHistory.query.contains("reviews(first:100)"))
        #expect(ReviewHistory.query.contains("submittedAt state viewerDidAuthor"))
    }

    @Test func copiesHistoryIntoSnapshots() async throws {
        let json = try textFixture("github-reviewed.json")
        let runner = FakeRunner { _, arguments in
            let history = arguments.contains("query=\(ReviewHistory.query)")
            return ProcessOutput(status: 0, stdout: history ? json : "[]", stderr: "")
        }
        let store = ActivityStore(
            store: SnapshotStore(directory: temporaryFolder()), runner: runner, locateGH: { "/mock/gh" }
        )
        await store.refreshGitHub(at: now)
        #expect(store.reviewedDays?.count == 7)
        let calls = runner.calls.filter { $0.contains("query=\(ReviewHistory.query)") }
        #expect(calls.count == 1)
        var snapshot = WidgetSnapshot(date: now)
        snapshot.copyLists(from: store)
        #expect(snapshot.reviewedDays == store.reviewedDays)
    }

    @Test func aFailedRefreshKeepsThePreviousHistory() async throws {
        let json = try textFixture("github-reviewed.json")
        let from = ReviewHistory.start(at: now).ISO8601Format()
        let search = "search=is:pr reviewed-by:@me updated:>=\(from)"
        let runner = FakeRunner { _, arguments in
            let history = arguments.contains("query=\(ReviewHistory.query)")
            let failed = history && !arguments.contains(search)
            return ProcessOutput(status: failed ? 1 : 0, stdout: history ? json : "[]", stderr: "")
        }
        let store = ActivityStore(
            store: SnapshotStore(directory: temporaryFolder()), runner: runner, locateGH: { "/mock/gh" }
        )
        await store.refreshGitHub(at: now)
        let previous = store.reviewedDays
        #expect(previous != nil)
        await store.refreshGitHub(at: now.addingTimeInterval(86400))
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

    @Test(arguments: [0, 1, 2])
    func truncatedSearchOrReviewsDiscardTheIncompleteWeek(connection: Int) async throws {
        var json = try textFixture("github-reviewed.json")
        let marker = "\"hasNextPage\": false"
        let ranges = json.ranges(of: marker)
        json.replaceSubrange(ranges[connection], with: "\"hasNextPage\": true")
        #expect(ReviewHistory.page(Data(json.utf8)) == nil)
        let output = json
        let runner = FakeRunner { _, _ in ProcessOutput(status: 0, stdout: output, stderr: "") }
        #expect(await ReviewHistoryCollector(runner: runner).read(
            tool: "/mock/gh", at: now, calendar: calendar()
        ) == nil)
        #expect(runner.calls.count == 1)
    }
}
