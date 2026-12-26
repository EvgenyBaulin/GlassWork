import Foundation
import GlassWorkCore
import os
import SwiftUI

/// The language the app's own text is in. It follows the setting at once: `loc` reads the catalog of the chosen
/// language instead of the one macOS picked when the app started.
public enum AppLocalization {
    /// One language for the code inside, without touching the app's setting. For previews and snapshot tests,
    /// which run side by side.
    @TaskLocal public static var override: AppLanguage?

    public struct Current {
        /// The catalog of the language shown, or the package's own when that language has none.
        public let bundle: Bundle
        /// Numbers inside the text, and the plural rules, follow the language too.
        public let locale: Locale
    }

    public static var current: Current {
        Current(bundle: bundle(for: localization), locale: locale)
    }

    /// The localization `loc` reads now, like `en` or `ru`.
    public static var localization: String? {
        guard let override else {
            return RegionalFormat.state.localization(available: available, launchChoice: launchChoice)
        }
        if override == .system, RegionalFormat.systemLanguages == nil {
            return launchChoice
        }
        return override.localization(available: available, systemLanguages: RegionalFormat.systemLanguages ?? [])
    }

    /// The shared locale, in the overridden language while there is one.
    public static var locale: Locale {
        guard let override else { return RegionalFormat.locale }
        var settings = RegionalFormat.settings
        settings.language = override
        return settings.locale()
    }

    /// `locale` for figures: see `RegionalFormat.numberLocale(for:base:)`.
    public static var numberLocale: Locale {
        RegionalFormat.numberLocale(for: locale)
    }

    /// The catalog's languages, without `Base`.
    static let available = Bundle.module.localizations.filter { $0 != "Base" }

    /// What macOS picked for this process when it started: System until the app knows the system's languages.
    static let launchChoice = Bundle.module.preferredLocalizations.first

    /// The `.lproj` folder of one language, read as a bundle of its own so the lookup does not fall back to the
    /// language macOS chose at launch.
    static func bundle(for localization: String?) -> Bundle {
        guard let localization else { return .module }
        return bundles.withLock { cache in
            if let bundle = cache[localization] {
                return bundle
            }
            let bundle = Bundle.module.path(forResource: localization, ofType: "lproj").flatMap(Bundle.init(path:))
                ?? .module
            cache[localization] = bundle
            return bundle
        }
    }

    private static let bundles = OSAllocatedUnfairLock<[String: Bundle]>(initialState: [:])
}

extension Date.FormatStyle {
    /// Month and weekday names in the language `loc` writes in, with the chosen clock and region.
    var inAppLanguage: Date.FormatStyle {
        var style = self
        style.locale = AppLocalization.locale
        return style
    }
}

public extension View {
    /// Dates and numbers that SwiftUI formats itself follow the app's language and clock. For the root of each
    /// window and panel.
    func appLocale() -> some View {
        modifier(AppLocaleModifier())
    }
}

private struct AppLocaleModifier: ViewModifier {
    func body(content: Content) -> some View {
        content.environment(\.locale, AppLocalization.locale)
    }
}
