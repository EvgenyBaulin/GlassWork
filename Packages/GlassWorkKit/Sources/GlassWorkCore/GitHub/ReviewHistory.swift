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
        public let state: String
        public let viewerDidAuthor: Bool
    }

    public struct Page: Sendable {
        public let reviews: [Review]
    }

    /// Individual reviews preserve earlier submissions on the same PR; contributions only expose the latest one.
    /// viewerDidAuthor avoids a separate login lookup before this query.
    public static let query = "query($search:String!){search(type:ISSUE,query:$search,first:100){"
        + "nodes{...on PullRequest{reviews(first:100){nodes{id submittedAt state viewerDidAuthor}"
        + "pageInfo{hasNextPage}}}} pageInfo{hasNextPage}}}"

    /// A failed or partial GraphQL answer must not replace the last complete week with zeroes.
    public static func page(_ json: Data) -> Page? {
        struct PageInfo: Decodable { let hasNextPage: Bool }
        struct Reviews: Decodable {
            let nodes: [Review]
            let pageInfo: PageInfo
        }
        struct Node: Decodable { let reviews: Reviews }
        struct Search: Decodable {
            let nodes: [Node]
            let pageInfo: PageInfo
        }
        struct Payload: Decodable { let search: Search }
        struct Root: Decodable {
            let data: Payload?
            let errors: [GraphError]?
        }
        struct GraphError: Decodable { let message: String }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let root = try? decoder.decode(Root.self, from: json),
              root.errors?.isEmpty != false,
              let search = root.data?.search,
              !search.pageInfo.hasNextPage,
              search.nodes.allSatisfy({ !$0.reviews.pageInfo.hasNextPage })
        else { return nil }
        return Page(reviews: search.nodes.flatMap(\.reviews.nodes))
    }

    public static func start(at now: Date, calendar: Calendar = .current) -> Date {
        calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: now)) ?? now
    }

    /// Calendar days keep the chart aligned with local midnight, including weeks with a clock change.
    public static func days(_ reviews: [Review], at now: Date, calendar: Calendar = .current) -> [ReviewDay] {
        let start = start(at: now, calendar: calendar)
        var seen = Set<String>()
        var counts: [Date: Int] = [:]
        for review in reviews {
            guard review.viewerDidAuthor, review.state != "PENDING",
                  let date = review.submittedAt, date >= start, date <= now,
                  seen.insert(review.id).inserted
            else { continue }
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

    func read(tool: String, at now: Date, calendar: Calendar = .current) async -> [ReviewDay]? {
        let from = ReviewHistory.start(at: now, calendar: calendar).ISO8601Format()
        let arguments = [
            "api", "graphql", "-f", "query=\(ReviewHistory.query)",
            "-f", "search=is:pr reviewed-by:@me updated:>=\(from)",
        ]
        guard let output = try? await runner.run(tool, arguments: arguments, timeout: 20),
              output.status == 0, let page = ReviewHistory.page(Data(output.stdout.utf8))
        else { return nil }
        return ReviewHistory.days(page.reviews, at: now, calendar: calendar)
    }
}
