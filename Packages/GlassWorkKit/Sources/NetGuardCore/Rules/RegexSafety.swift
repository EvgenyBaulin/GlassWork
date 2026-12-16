import Foundation

/// Accepts only `regexp:` rules whose matching time is provably small on a host name (at most
/// `maxSubject` bytes). Anything the check cannot prove safe is rejected.
///
/// The bound counts how many ways a backtracking matcher can split the subject between the parts of the
/// pattern, as `n^exponent × factor` for a subject of length `n`:
/// - a repetition with a variable count can end at any of `n` places, unless the character that comes
///   next decides it (`\d+\.`, `[a-z]*$`, `ads?[0-9]`): then it never has to be tried at another length;
/// - alternatives multiply the work by their number, unless their first characters tell them apart
///   (`(foo|bar)`);
/// - a repetition of a group is accepted only when every round of the group can match in one way
///   (`([a-z0-9-]+\.)*`), which rules out nested repetitions such as `(a+)+`, `(a|aa)+` or `(x+){3}`;
/// - a pattern not anchored with `^` is tried from each of the `n` positions.
///
/// At most `maxExponent` and `maxFactor` are accepted. Backreferences, lookaround, set operations and
/// escapes that are not plain sets of characters are rejected (see `RegexParser`).
public enum RegexSafety {
    public static let maxLength = 256
    /// Host names are at most 253 bytes; longer subjects are never matched against a regular expression.
    public static let maxSubject = 253
    static let maxExponent = 2
    static let maxFactor = 16

    public static func isSafe(_ pattern: String) -> Bool {
        guard let cost = cost(of: pattern) else { return false }
        return cost.exponent <= maxExponent && cost.factor <= maxFactor
    }

    /// The bound for `pattern`, or nil when it is too long or uses something the analysis does not cover.
    static func cost(of pattern: String) -> Cost? {
        var parser = RegexParser(pattern)
        guard !parser.chars.isEmpty, parser.chars.count <= maxLength, let nodes = parser.parse(),
              var cost = cost(nodes, follow: .empty)
        else { return nil }
        if case .anchor(start: true) = nodes.first {
            return cost
        }
        cost.exponent += 1
        return cost
    }

    /// `n^exponent × factor` ways to match.
    struct Cost: Equatable {
        static let one = Cost(exponent: 0, factor: 1)
        /// Keeps the numbers small; anything this large is rejected anyway.
        static let cap = 1 << 20

        var exponent: Int
        var factor: Int

        static func * (lhs: Cost, rhs: Cost) -> Cost {
            Cost(
                exponent: min(lhs.exponent + rhs.exponent, cap),
                factor: min(lhs.factor * rhs.factor, cap)
            )
        }

        static func *= (lhs: inout Cost, rhs: Cost) {
            lhs = lhs * rhs
        }

        /// An upper bound of the sum.
        static func + (lhs: Cost, rhs: Cost) -> Cost {
            Cost(exponent: max(lhs.exponent, rhs.exponent), factor: min(lhs.factor + rhs.factor, cap))
        }

        func power(_ count: Int) -> Cost {
            (0 ..< count).reduce(Cost.one) { result, _ in result * self }
        }
    }

    /// Ways to match `nodes` from a given position, when `follow` holds the characters that can come
    /// right after them.
    private static func cost(_ nodes: [RegexNode], follow: RegexCharSet) -> Cost? {
        var total = Cost.one
        var after = follow
        for node in nodes.reversed() {
            guard let nodeCost = cost(node, follow: after) else { return nil }
            total *= nodeCost
            after = nullable(node) ? first(node).union(after) : first(node)
        }
        return total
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
            // Only one alternative can start at a given character.
            return Cost(exponent: costs.map(\.exponent).max() ?? 0, factor: costs.map(\.factor).max() ?? 1)
        }
        return costs.dropFirst().reduce(costs[0], +)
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

    private static func repetitionCost(_ inner: RegexNode, min: Int, max: Int?, follow: RegexCharSet) -> Cost? {
        let repeats = max.map { $0 > 1 } ?? true
        let starts = first(inner)
        guard let innerCost = cost(inner, follow: repeats ? starts.union(follow) : follow) else { return nil }
        if let max, max == min {
            return innerCost.power(min)
        }
        // The next character decides whether another round starts.
        let decided = !nullable(inner) && !starts.intersects(follow)
        guard repeats else {
            return decided ? innerCost : innerCost * Cost(exponent: 0, factor: 2)
        }
        // Rounds that could each match in several ways multiply without bound.
        guard innerCost == .one, !nullable(inner) else { return nil }
        return decided ? .one : Cost(exponent: 1, factor: 1)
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
