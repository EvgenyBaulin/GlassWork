import Foundation

/// The app's own language, kept where macOS looks for it: `AppleLanguages` in the app's defaults.
/// The app's text follows the setting at once (`RegionalFormat`); this is for what macOS draws itself,
/// such as the standard menu items and open panels, which follow it the next time the app starts.
public enum LanguageOverride {
    private static let key = "AppleLanguages"

    /// What the app's own domain holds. `standard.array(forKey:)` would also see the system list,
    /// which would make every Mac look like it had an override.
    public static func stored(
        defaults: UserDefaults = .standard,
        domain: String = Bundle.main.bundleIdentifier ?? ""
    ) -> AppLanguage {
        let languages = defaults.persistentDomain(forName: domain)?[key] as? [String]
        let code = languages?.first.map { String($0.prefix(2)) }
        return AppLanguage(languageCode: code)
    }

    public static func apply(
        _ language: AppLanguage,
        defaults: UserDefaults = .standard,
        domain: String = Bundle.main.bundleIdentifier ?? ""
    ) {
        guard stored(defaults: defaults, domain: domain) != language else { return }
        if let code = language.languageCode {
            defaults.set([code], forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }

    /// The languages set for the whole Mac. `Locale.preferredLanguages` would put the app's override first.
    public static func systemLanguages(defaults: UserDefaults = .standard) -> [String] {
        let global = defaults.persistentDomain(forName: UserDefaults.globalDomain)?[key] as? [String]
        return global ?? Locale.preferredLanguages
    }
}

public extension AppLanguage {
    /// Which of the `available` localizations to show: the chosen one, or on System the first of the system's
    /// languages the app has, and English when it has none of them.
    func localization(available: [String], systemLanguages: [String]) -> String? {
        if let languageCode, available.contains(languageCode) {
            return languageCode
        }
        let wanted = Set(systemLanguages.compactMap { Locale.Language(identifier: $0).languageCode })
        // With nothing in common Foundation still answers, with whichever language comes first.
        let match = Bundle.preferredLocalizations(from: available, forPreferences: systemLanguages).first { code in
            Locale.Language(identifier: code).languageCode.map(wanted.contains) ?? false
        }
        return match ?? (available.contains("en") ? "en" : available.first)
    }
}
