import Foundation

/// Whether a regular expression matches every host name. A pattern that can match without consuming a
/// character finds that empty match somewhere in any host (`a|`, `(foo|)`, `a*`, `^`, `\b`), unless the
/// empty match needs both `^` and `$` (`^$`, `^(a|)$`): then it matches only an empty name, which never
/// occurs. Such a pattern in allow-only mode would allow every site, so it is refused.
enum RegexEmptyMatch {
    /// Which edge anchors an empty match needs, as a bit mask of the combinations that can occur:
    /// bit `k` with `k & 1` = needs `^`, `k & 2` = needs `$`.
    private typealias Paths = UInt8

    private static let none: Paths = 0
    private static let free: Paths = 1 << 0
    private static let startOnly: Paths = 1 << 1
    private static let endOnly: Paths = 1 << 2
    private static let bothEdges: Paths = 1 << 3

    /// nil when the pattern is not modelled (the safety check refuses it anyway).
    static func matchesEveryHost(_ pattern: String) -> Bool? {
        var parser = RegexParser(pattern)
        guard let nodes = parser.parse() else { return nil }
        return paths(nodes) & ~bothEdges != 0
    }

    private static func paths(_ nodes: [RegexNode]) -> Paths {
        nodes.reduce(free) { combine($0, paths($1)) }
    }

    private static func paths(_ node: RegexNode) -> Paths {
        switch node {
        case .char:
            return none
        case let .anchor(anchor):
            switch anchor {
            case .start: return startOnly
            case .end: return endOnly
            // Holds at some position of nearly every host name.
            case .wordBoundary: return free
            }
        case let .group(branches):
            return branches.reduce(none) { $0 | paths($1) }
        case let .repetition(inner, min, _):
            let rounds = closure(paths(inner))
            return min == 0 ? free | rounds : rounds
        }
    }

    /// Every combination reachable by one or more rounds.
    private static func closure(_ paths: Paths) -> Paths {
        var result = paths
        while true {
            let next = result | combine(result, paths)
            if next == result {
                return result
            }
            result = next
        }
    }

    /// The combinations of a path through `lhs` followed by a path through `rhs`.
    private static func combine(_ lhs: Paths, _ rhs: Paths) -> Paths {
        var result = none
        for left in 0 ..< 4 where lhs & (1 << left) != 0 {
            for right in 0 ..< 4 where rhs & (1 << right) != 0 {
                result |= 1 << (left | right)
            }
        }
        return result
    }
}
