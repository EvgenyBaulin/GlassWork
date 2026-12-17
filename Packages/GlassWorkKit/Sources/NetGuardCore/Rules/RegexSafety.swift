import Foundation

/// Accepts only `regexp:` rules whose matching time is provably small on a host name (at most
/// `maxSubject` bytes). Anything the check cannot prove safe is rejected.
///
/// The check bounds the steps of a backtracking matcher on a subject of `n = maxSubject` characters. Each
/// part of the pattern has a number of ways it can match from one position (how often the rest is tried
/// again after it) and the work of matching it once; along a sequence, the work of each part is counted
/// once for every way the parts before it matched:
/// - a repetition scans up to `n` characters, and can end at any of them, unless the character that comes
///   next decides where it ends (`\d+\.`, `[a-z]*$`, `ads?[0-9]`): then it ends in one way;
/// - alternatives add up, unless their first characters tell them apart (`(foo|bar)`);
/// - a repetition of a group is accepted only when every round can match in one way
///   (`([a-z0-9-]+\.)*`), which rules out nested repetitions such as `(a+)+`, `(a|aa)+`;
/// - a pattern not anchored with `^` is tried from each of the `n` positions.
///
/// At most `maxSteps` (16·n²) are accepted, so `^a*a*a*b` (n³) is not. Patterns with characters outside
/// ASCII are rejected: Unicode case folding (the Kelvin sign matches `k`) is not modelled. Backreferences,
/// lookaround, set operations and escapes that are not plain sets of characters are rejected too (see
/// `RegexParser`).
public enum RegexSafety {
    public static let maxLength = 256
    /// Host names are at most 253 bytes; longer subjects are never matched against a regular expression.
    public static let maxSubject = 253
    static let subject = Double(maxSubject)
    static let maxSteps = 16 * subject * subject
    /// All regular expressions of a rule set together, for one host name: two rules at the per-rule bound.
    /// Measured worst cases take up to about 20 ns per counted step, so this stays near 40 ms.
    static let maxTotalSteps = 2 * maxSteps

    public static func isSafe(_ pattern: String) -> Bool {
        guard let steps = steps(of: pattern) else { return false }
        return steps <= maxSteps
    }

    /// Only ASCII characters (the analysis models ASCII case folding only).
    public static func isASCII(_ pattern: String) -> Bool {
        pattern.unicodeScalars.allSatisfy(\.isASCII)
    }

    /// The bound for `pattern`, or nil when it is too long, not ASCII, or uses something the analysis does
    /// not cover.
    static func steps(of pattern: String) -> Double? {
        var parser = RegexParser(pattern)
        guard isASCII(pattern), !parser.chars.isEmpty, parser.chars.count <= maxLength,
              let nodes = parser.parse(), let cost = cost(nodes, follow: .empty)
        else { return nil }
        if case .anchor(.start) = nodes.first {
            return cost.work
        }
        return cost.work * subject
    }

    /// From one position: in how many ways a part can match, and the steps of matching it once.
    struct Cost: Equatable {
        static let one = Cost(ways: 1, work: 1)

        var ways: Double
        var work: Double
    }

    /// Cost of `nodes` in sequence, when `follow` holds the characters that can come right after them.
    private static func cost(_ nodes: [RegexNode], follow: RegexCharSet) -> Cost? {
        var follows = [RegexCharSet](repeating: follow, count: nodes.count)
        var after = follow
        for index in nodes.indices.reversed() {
            follows[index] = after
            let node = nodes[index]
            after = nullable(node) ? first(node).union(after) : first(node)
        }
        var entries = 1.0
        var work = 0.0
        for (node, nodeFollow) in zip(nodes, follows) {
            guard let nodeCost = cost(node, follow: nodeFollow) else { return nil }
            work += entries * nodeCost.work
            entries *= nodeCost.ways
        }
        return Cost(ways: entries, work: work + entries)
    }

    private static func cost(_ node: RegexNode, follow: RegexCharSet) -> Cost? {
        switch node {
        case .char, .anchor:
            .one
        case let .group(branches):
            alternativesCost(branches, follow: follow)
        case let .repetition(inner, min, max):
            repetitionCost(inner, min: min, max: max, follow: follow)
        }
    }

    private static func alternativesCost(_ branches: [[RegexNode]], follow: RegexCharSet) -> Cost? {
        var costs: [Cost] = []
        for branch in branches {
            guard let cost = cost(branch, follow: follow) else { return nil }
            costs.append(cost)
        }
        guard costs.count > 1 else { return costs.first ?? .one }
        if distinguishable(branches) {
            // Only one alternative can start at a given character; the others fail at once.
            let work = (costs.map(\.work).max() ?? 1) + Double(costs.count)
            return Cost(ways: costs.map(\.ways).max() ?? 1, work: work)
        }
        return Cost(ways: costs.map(\.ways).reduce(0, +), work: costs.map(\.work).reduce(0, +))
    }

    private static func repetitionCost(_ inner: RegexNode, min: Int, max: Int?, follow: RegexCharSet) -> Cost? {
        let repeats = max.map { $0 > 1 } ?? true
        let starts = first(inner)
        guard let round = cost(inner, follow: repeats ? starts.union(follow) : follow) else { return nil }
        // The next character decides whether another round starts.
        let decided = !nullable(inner) && !starts.intersects(follow)
        if let max, max == min {
            var entries = 1.0
            var work = 0.0
            for _ in 0 ..< min {
                work += entries * round.work
                entries *= round.ways
            }
            return Cost(ways: entries, work: work + 1)
        }
        guard repeats else {
            return Cost(ways: decided ? round.ways : round.ways + 1, work: round.work + 1)
        }
        // Rounds that could each match in several ways multiply without bound.
        guard round.ways == 1, !nullable(inner) else { return nil }
        let rounds = Swift.min(Double(max ?? Int.max), subject)
        let counts = Swift.min(Double((max ?? Int.max) - min) + 1, subject + 1)
        // Every round is matched once, then each shorter count is tried on the way back.
        return Cost(ways: decided ? 1 : counts, work: rounds * round.work + counts)
    }

    /// No alternative can match empty, and their first characters do not overlap.
    private static func distinguishable(_ branches: [[RegexNode]]) -> Bool {
        var seen = RegexCharSet.empty
        for branch in branches {
            let set = first(branch)
            guard !nullable(branch), !set.intersects(seen) else { return false }
            seen = seen.union(set)
        }
        return true
    }

    private static func first(_ node: RegexNode) -> RegexCharSet {
        switch node {
        case let .char(set): set
        case .anchor: .empty
        case let .group(branches): branches.reduce(.empty) { $0.union(first($1)) }
        case let .repetition(inner, _, _): first(inner)
        }
    }

    private static func first(_ nodes: [RegexNode]) -> RegexCharSet {
        var set = RegexCharSet.empty
        for node in nodes {
            set = set.union(first(node))
            if !nullable(node) {
                break
            }
        }
        return set
    }

    private static func nullable(_ node: RegexNode) -> Bool {
        switch node {
        case .char: false
        case .anchor: true
        case let .group(branches): branches.contains { nullable($0) }
        case let .repetition(inner, min, _): min == 0 || nullable(inner)
        }
    }

    private static func nullable(_ nodes: [RegexNode]) -> Bool {
        nodes.allSatisfy { nullable($0) }
    }
}
