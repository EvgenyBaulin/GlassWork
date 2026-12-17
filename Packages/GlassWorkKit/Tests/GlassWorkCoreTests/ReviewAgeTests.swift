import Foundation
@testable import GlassWorkCore
import Testing

struct ReviewAgeTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test(arguments: [true, false])
    func rowAgeAndBucketsUseTheRequestDateWithCreationFallback(hasRequestDate: Bool) {
        let pull = PullRequest(
            title: "Fix", repository: "me/app", number: 1, url: "https://x/1", updatedAt: now,
            createdAt: now.addingTimeInterval(-10 * 86400),
            requestedAt: hasRequestDate ? now.addingTimeInterval(-3600) : nil
        )
        let expected: TimeInterval = hasRequestDate ? 3600 : 10 * 86400
        let wait = ReviewWait(reviews: [pull], now: now)

        #expect(pull.waitAge(at: now) == expected)
        #expect(wait.oldest == expected)
        #expect(wait.fresh == (hasRequestDate ? 1 : 0))
        #expect(wait.stale == (hasRequestDate ? 0 : 1))
    }

    @Test func unknownDatesHaveNoAgeAndFutureDatesClampToZero() {
        var pull = PullRequest(
            title: "Fix", repository: "me/app", number: 1, url: "https://x/1", updatedAt: now
        )
        #expect(pull.waitAge(at: now) == nil)
        pull.requestedAt = now.addingTimeInterval(60)
        #expect(pull.waitAge(at: now) == 0)
    }

    @MainActor
    @Test(arguments: ["known", "missing", "failed"])
    func refreshCarriesRequestDatesIntoReviewRows(request: String) async throws {
        let runner = FakeRunner { _, arguments in
            let output: String
            if arguments.first == "search" {
                output = #"""
                [{"title":"Fix","repository":{"nameWithOwner":"me/app"},"number":1,"url":"https://x/1",
                  "updatedAt":"2026-11-03T10:00:00Z","createdAt":"2026-11-01T08:00:00Z"}]
                """#
            } else if arguments.last?.contains(GitHubParser.reviewRequestQuery) == true {
                if request == "failed" {
                    return ProcessOutput(status: 1, stdout: "", stderr: "unavailable")
                }
                output = request == "missing" ? "{}" : #"""
                {"data":{"requested":{"nodes":[{"url":"https://x/1","timelineItems":{"nodes":[
                  {"createdAt":"2026-11-03T08:00:00Z","requestedReviewer":{"isViewer":true}}
                ]}}]}}}
                """#
            } else {
                output = "{}"
            }
            return ProcessOutput(status: 0, stdout: output, stderr: "")
        }
        let activity = ActivityStore(
            store: SnapshotStore(directory: temporaryFolder()), runner: runner, locateGH: { "/fake/gh" }
        )
        await activity.refreshGitHub()
        let pull = try #require(activity.reviews.first)
        let date = try #require(ISO8601DateFormatter().date(from: "2026-11-03T10:00:00Z"))
        let expected: TimeInterval = request == "known" ? 7200 : 50 * 3600

        #expect((pull.requestedAt != nil) == (request == "known"))
        #expect(pull.waitAge(at: date) == expected)
        #expect(ReviewWait(reviews: activity.reviews, now: date).oldest == expected)
    }
}
