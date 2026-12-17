import Foundation

/// A line of a site list that the filter cannot use, and why.
public struct ListRuleIssue: Equatable, Sendable {
    /// The list reference, e.g. `geosite:category-ads`.
    public let list: String
    /// 1-based line within the list.
    public let line: Int
    public let text: String
    public let kind: RuleIssue.Kind

    public init(list: String, line: Int, text: String, kind: RuleIssue.Kind) {
        self.list = list
        self.line = line
        self.text = text
        self.kind = kind
    }
}

/// Replaces `geosite:` lines by the rules of their lists. The user's own lines come first, then the
/// lists in the order of their `geosite:` lines, so the user's regular expressions are counted against
/// the per-host budget first (see `RegexSafety.maxTotalSteps`). A rule already added is not repeated.
enum RuleExpansion {
    struct Origin: Equatable {
        let list: String
        let line: Int
    }

    /// The expanded rules and, for each, the list line it came from (nil for the user's own lines).
    static func expand(_ lines: [String], lists: [String: [String]]) -> (rules: [String], origins: [Origin?]) {
        var rules: [String] = []
        var origins: [Origin?] = []
        var references: [SiteListReference] = []
        for line in lines {
            if RuleSet.isListLine(line) {
                if let reference = RuleSet.listReferences(in: line).first {
                    references.append(reference)
                }
            } else {
                rules.append(line)
                origins.append(nil)
            }
        }
        var seen = Set<String>()
        for reference in references {
            for (index, rule) in (lists[reference.key] ?? []).enumerated() where seen.insert(rule).inserted {
                rules.append(rule)
                origins.append(Origin(list: reference.key, line: index + 1))
            }
        }
        return (rules, origins)
    }

    /// The list lines the filter cannot use, in order.
    static func listIssues(_ lines: [String], lists: [String: [String]]) -> [ListRuleIssue] {
        let (rules, origins) = expand(lines, lists: lists)
        guard origins.contains(where: { $0 != nil }) else { return [] }
        return RuleSet.parse(rules.joined(separator: "\n")).issues.compactMap { issue in
            let index = issue.line - 1
            guard origins.indices.contains(index), let origin = origins[index] else { return nil }
            return ListRuleIssue(list: origin.list, line: origin.line, text: rules[index], kind: issue.kind)
        }
    }
}
