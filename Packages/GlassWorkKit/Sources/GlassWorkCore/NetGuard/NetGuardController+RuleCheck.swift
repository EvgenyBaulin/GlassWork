import NetGuardCore

extension NetGuardController {
    /// What the state machine gets: the saved settings, with a temporary pause as its end time.
    var engineSettings: GuardSettings {
        var value = store.settings
        value.pausedUntil = isProtectionPaused ? pauseEnds : nil
        return value
    }
}

public extension NetGuardController {
    /// The confirmed way out of a damaged settings file: defaults replace it, so protection is off until a
    /// country is allowed again.
    func resetSettings() {
        pauseProtection(until: nil)
        updateSettings(replacingDamaged: true) { $0 = GuardSettings() }
    }

    /// Checks the current editor draft locally without publishing it to the filter.
    func checkRule(host: String, draft: String) -> RuleCheck {
        var value = settings
        value.rulesText = draft
        return RuleCheck(
            host: host, settings: value, lists: siteLists.expansions(forRules: draft),
            listProblems: siteLists.expansionProblems(forRules: draft),
            listsIncomplete: siteLists.incompleteExpansion(forRules: draft)
        )
    }
}
