import Foundation

/// A local explanation using exactly the expansion and matcher used by the filter.
public struct RuleCheck: Equatable, Sendable {
    public let host: String?
    public let matchedRule: String?
    public let pausesWhenCountryIsWrong: Bool
    public let hasIncompleteRules: Bool

    /// `listProblems`: a referenced list (or one it includes) is not downloaded, failed or was cut short.
    /// `listsIncomplete`: some of the domains they name are unknown (not downloaded or cut short).
    public init(
        host input: String,
        settings: GuardSettings,
        lists: [String: [String]] = [:],
        listProblems: Bool = false,
        listsIncomplete: Bool = false
    ) {
        let candidate = HostNormalizer.normalize(input)
        let name = candidate.flatMap { value -> String? in
            guard !value.contains(where: \.isWhitespace), !value.contains(":"), !value.contains("/"),
                  value.utf8.count <= 253 else { return nil }
            return value
        }
        host = name
        // Unreadable settings pause everything, whatever the rules seem to say. Without a valid name there is
        // nothing to match, and large lists are not compiled for nothing.
        guard let name, !settings.unreadable else {
            matchedRule = nil
            pausesWhenCountryIsWrong = settings.unreadable
            hasIncompleteRules = settings.unreadable
            return
        }
        let lines = settings.rulesText.components(separatedBy: .newlines)
        let expanded = RuleExpansion.expand(lines, lists: lists).rules.joined(separator: "\n")
        let parsed = RuleSet.parse(expanded)
        matchedRule = parsed.rules.match(name)
        // As the filter does: with a list not there, block-listed mode pauses every site.
        let unknown = listsIncomplete
            || RuleSet.listReferences(in: settings.rulesText).contains { lists[$0.key] == nil }
        pausesWhenCountryIsWrong = settings.mode == .blockListed ? unknown || matchedRule != nil : matchedRule == nil
        hasIncompleteRules = listProblems || !RuleSet.parse(settings.rulesText).issues.isEmpty
            || !parsed.issues.isEmpty
            || RuleSet.listReferences(in: settings.rulesText).contains { lists[$0.key]?.isEmpty != false }
    }
}
