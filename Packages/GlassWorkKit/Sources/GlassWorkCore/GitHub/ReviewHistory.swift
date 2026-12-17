import Foundation

public struct ReviewDay: Codable, Sendable, Equatable {
    public let date: Date
    public let count: Int

    public init(date: Date, count: Int) {
        self.date = date
        self.count = count
    }
}

public enum ReviewHistory {
    public struct Review: Decodable, Sendable {
        public let id: String
        public let submittedAt: Date?
    }

    public struct Page: Sendable {
        public let reviews: [Review]
        public let nextCursor: String?
    }

    public static let query = "query($from:DateTime!,$to:DateTime!,$after:String){viewer{"
        + "contributionsCollection(from:$from,to:$to){pullRequestReviewContributions(first:100,after:$after){"
        + "nodes{pullRequestReview{id submittedAt}} pageInfo{hasNextPage endCursor}}}}}"

    /// A failed or partial GraphQL answer must not replace the last complete week with zeroes.
    public static func page(_ json: Data) -> Page? {
        struct Node: Decodable { let pullRequestReview: Review }
        struct PageInfo: Decodable {
            let hasNextPage: Bool
            let endCursor: String?
        }
        struct Connection: Decodable {
            let nodes: [Node]
            let pageInfo: PageInfo
        }
        struct Collection: Decodable { let pullRequestReviewContributions: Connection }
        struct Viewer: Decodable { let contributionsCollection: Collection }
        struct Payload: Decodable { let viewer: Viewer }
        struct Root: Decodable {
            let data: Payload?
            let errors: [GraphError]?
        }
        struct GraphError: Decodable { let message: String }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let root = try? decoder.decode(Root.self, from: json),
              root.errors?.isEmpty != false,
              let connection = root.data?.viewer.contributionsCollection.pullRequestReviewContributions,
              !connection.pageInfo.hasNextPage || connection.pageInfo.endCursor != nil
        else { return nil }
        return Page(
            reviews: connection.nodes.map(\.pullRequestReview),
            nextCursor: connection.pageInfo.hasNextPage ? connection.pageInfo.endCursor : nil
        )
    }

    public static func start(at now: Date, calendar: Calendar = .current) -> Date {
        calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: now)) ?? now
    }

    /// Calendar days keep the chart aligned with local midnight, including weeks with a clock change.
    public static func days(_ reviews: [Review], at now: Date, calendar: Calendar = .current) -> [ReviewDay] {
        let start = start(at: now, calendar: calendar)
        var seen = Set<String>()
        var counts: [Date: Int] = [:]
        for review in reviews where seen.insert(review.id).inserted {
            guard let date = review.submittedAt, date >= start, date <= now else { continue }
            counts[calendar.startOfDay(for: date), default: 0] += 1
        }
        return (0 ..< 7).compactMap { offset in
            calendar.date(byAdding: .day, value: offset, to: start).map {
                ReviewDay(date: $0, count: counts[$0, default: 0])
            }
        }
    }
}

struct ReviewHistoryCollector: Sendable {
    let runner: ProcessRunning

    func read(tool: String, at now: Date) async -> [ReviewDay]? {
        let calendar = Calendar.current
        let from = ReviewHistory.start(at: now, calendar: calendar).ISO8601Format()
        var reviews: [ReviewHistory.Review] = []
        var cursor: String?
        var seen = Set<String>()
        repeat {
            var arguments = [
                "api", "graphql", "-f", "query=\(ReviewHistory.query)",
                "-f", "from=\(from)", "-f", "to=\(now.ISO8601Format())",
            ]
            if let cursor { arguments += ["-f", "after=\(cursor)"] }
            guard let output = try? await runner.run(tool, arguments: arguments, timeout: 20),
                  output.status == 0, let page = ReviewHistory.page(Data(output.stdout.utf8))
            else { return nil }
            reviews += page.reviews
            cursor = page.nextCursor
            if let cursor, !seen.insert(cursor).inserted { return nil }
        } while cursor != nil
        return ReviewHistory.days(reviews, at: now, calendar: calendar)
    }
}
