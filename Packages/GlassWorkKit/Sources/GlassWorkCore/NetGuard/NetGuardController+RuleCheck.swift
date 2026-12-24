import NetGuardCore

public extension NetGuardController {
    /// Checks the current editor draft locally without publishing it to the filter.
    func checkRule(host: String, draft: String) -> RuleCheck {
        var value = settings
        value.rulesText = draft
        return RuleCheck(
            host: host, settings: value, lists: siteLists.expansions(forRules: draft),
            listProblems: siteLists.expansionProblems(forRules: draft)
        )
    }
}
