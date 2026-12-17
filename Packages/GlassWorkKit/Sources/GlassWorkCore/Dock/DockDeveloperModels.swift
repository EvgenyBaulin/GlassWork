import Foundation

// swiftlint:disable nesting

/// What the Dock's GitHub widget shows, worked out from what the app already reads through `gh`.
public struct DockGitHubModel: Sendable, Equatable {
    public enum State: Sendable, Equatable {
        /// `gh` is not installed.
        case notInstalled
        /// `gh` has no login.
        case notSignedIn
        /// Nothing read yet.
        case loading
        case ready
    }

    public enum Dot: Sendable, Equatable {
        case passed, failed, running, none
    }

    public enum Checks: Sendable, Equatable {
        case failing(Int), running(Int), passing, none
    }

    /// Rows the card has room for.
    public static let rowLimit = 2
    public static let dotCount = 8

    public var state: State
    /// Every review waiting for the user.
    public var reviewCount: Int
    /// The newest of them, as many as fit.
    public var reviews: [PullRequestSummary]
    public var dots: [Dot]
    public var checks: Checks

    public init(github: WidgetGitHub?, access: WidgetGitHub.Access) {
        switch access {
        case .notInstalled: state = .notInstalled
        case .notSignedIn: state = .notSignedIn
        case .ready: state = github == nil ? .loading : .ready
        }
        let requested = github?.requested ?? []
        reviewCount = requested.count
        reviews = Array(requested.prefix(Self.rowLimit))
        let mine = github?.mine ?? []
        let passed = mine.reduce(0) { $0 + $1.checksPassed }
        let failed = mine.reduce(0) { $0 + $1.checksFailed }
        let running = mine.reduce(0) { $0 + $1.checksRunning }
        dots = Self.dots(passed: passed, failed: failed, running: running)
        if failed > 0 {
            checks = .failing(failed)
        } else if running > 0 {
            checks = .running(running)
        } else {
            checks = passed > 0 ? .passing : .none
        }
    }

    /// One dot per check up to `slots`; more checks than that share the dots in proportion, and a kind that
    /// exists never vanishes. The slots left over are empty.
    public static func dots(passed: Int, failed: Int, running: Int, slots: Int = dotCount) -> [Dot] {
        let total = passed + failed + running
        var counts = [(Dot.failed, failed), (.running, running), (.passed, passed)]
        if total > slots {
            counts = counts.map { kind, count in
                (kind, count == 0 ? 0 : max(1, Int((Double(count) / Double(total) * Double(slots)).rounded())))
            }
            // Rounding can overshoot; the biggest group gives way.
            while counts.reduce(0, { $0 + $1.1 }) > slots,
                  let biggest = counts.indices.max(by: { counts[$0].1 < counts[$1].1 })
            {
                counts[biggest].1 -= 1
            }
        }
        var result = counts.flatMap { Array(repeating: $0.0, count: $0.1) }
        result += Array(repeating: .none, count: max(slots - result.count, 0))
        // Passed first, as the design lists them, then what is still going, then what failed.
        let order: [Dot: Int] = [.passed: 0, .running: 1, .failed: 2, .none: 3]
        return result.sorted { order[$0, default: 3] < order[$1, default: 3] }
    }

    public var hasProblem: Bool {
        state == .notInstalled || state == .notSignedIn
    }
}

extension DockGitHubModel.Dot: Hashable {}

/// What the Dock's Endpoints widget shows, from the checks the app already runs for the Endpoints widgets.
public struct DockEndpointsModel: Sendable, Equatable {
    public struct Bar: Sendable, Equatable {
        public enum Kind: Sendable, Equatable {
            case ok, slow, down, empty
        }

        public var kind: Kind
        /// Height as a share of the bar's room, 0 to 1.
        public var fraction: Double
    }

    public struct Row: Sendable, Equatable, Identifiable {
        public var id: UUID
        public var name: String
        /// The last HTTP status; nil when the last check got no answer or none was made.
        public var status: Int?
        /// Nil before the first check.
        public var isUp: Bool?
        public var since: Date?
        public var bars: [Bar]
    }

    /// Rows the card has room for.
    public static let rowLimit = 3
    public static let rowBars = 8
    public static let offlineBars = 12

    public var rows: [Row]
    public var total: Int
    public var upCount: Int
    public var downCount: Int
    public var isOffline: Bool
    /// When the newest result came in.
    public var lastCheck: Date?
    /// One bar per half hour of the last day, all endpoints together: red where any was down.
    public var overall: [Bar]

    public init(
        endpoints: [Endpoint],
        stats: [UUID: EndpointStats],
        checks: [UUID: [EndpointCheck]],
        isOffline: Bool
    ) {
        self.isOffline = isOffline
        total = endpoints.count
        let all = endpoints.map { endpoint -> Row in
            let latest = checks[endpoint.id]?.last
            let stat = stats[endpoint.id]
            let isUp = stat?.isUp ?? latest.map { $0.isUp(expected: endpoint.expectedStatus) }
            return Row(
                id: endpoint.id,
                name: endpoint.url.host ?? endpoint.url.absoluteString,
                status: latest?.status,
                isUp: isUp,
                since: stat?.since,
                bars: Self.bars(stat?.bars ?? [], count: Self.rowBars)
            )
        }
        upCount = all.count { $0.isUp == true }
        downCount = all.count { $0.isUp == false }
        // What is wrong comes first, in the order the list has it.
        rows = Array((all.filter { $0.isUp == false } + all.filter { $0.isUp != false }).prefix(Self.rowLimit))
        lastCheck = checks.values.compactMap { $0.last?.date }.max()
        overall = Self.combined(endpoints.compactMap { stats[$0.id]?.bars })
    }

    /// The last `count` bars, each as tall as its response time is long. Short lists are filled at the front.
    public static func bars(_ source: [EndpointStats.Bar], count: Int) -> [Bar] {
        let tail = Array(source.suffix(count))
        let slowest = tail.compactMap(\.milliseconds).max() ?? 0
        let mapped = tail.map { bar -> Bar in
            if bar.isDown { return Bar(kind: .down, fraction: 1) }
            guard let milliseconds = bar.milliseconds, slowest > 0 else { return Bar(kind: .empty, fraction: 0.25) }
            return Bar(kind: bar.isSlow ? .slow : .ok, fraction: 0.4 + 0.6 * milliseconds / slowest)
        }
        return Array(repeating: Bar(kind: .empty, fraction: 0.25), count: max(count - mapped.count, 0)) + mapped
    }

    private static func combined(_ lists: [[EndpointStats.Bar]]) -> [Bar] {
        guard let length = lists.map(\.count).max() else { return [] }
        let merged = (0 ..< length).map { index -> EndpointStats.Bar in
            let slice = lists.compactMap { $0.count == length ? $0[index] : nil }
            let times = slice.compactMap(\.milliseconds)
            return EndpointStats.Bar(
                milliseconds: times.isEmpty ? nil : times.reduce(0, +) / Double(times.count),
                isDown: slice.contains { $0.isDown },
                isSlow: slice.contains { $0.isSlow }
            )
        }
        return bars(merged, count: length)
    }

    public func overall(last count: Int) -> [Bar] {
        let tail = Array(overall.suffix(count))
        return Array(repeating: Bar(kind: .empty, fraction: 0.25), count: max(count - tail.count, 0)) + tail
    }
}

// swiftlint:enable nesting
