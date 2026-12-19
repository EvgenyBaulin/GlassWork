import AppKit
import GlassWorkCore
@testable import GlassWorkUI
import os
import SnapshotTesting
import SwiftUI
import Testing

/// The language is switched in place: no test here changes the app's setting, as other suites read it meanwhile.
/// Needs the string catalog compiled into language folders, which the CI toolchain does not do.
@Suite(.enabled(if: AppLocalization.available.contains("ru")))
struct LiveLanguageTests {
    @Test func textComesFromTheChosenCatalog() {
        AppLocalization.$override.withValue(.russian) {
            #expect(AppLocalization.localization == "ru")
            #expect(loc("Settings") == "Настройки")
        }
        AppLocalization.$override.withValue(.english) {
            #expect(AppLocalization.localization == "en")
            #expect(loc("Settings") == "Settings")
            #expect(loc("Preset everyday") == "Everyday")
        }
    }

    @Test func pluralsFollowTheChosenLanguage() {
        AppLocalization.$override.withValue(.russian) {
            #expect(loc("\(2) words") == "2 слова")
            #expect(loc("\(5) words") == "5 слов")
        }
        AppLocalization.$override.withValue(.english) {
            #expect(loc("\(5) words") == "5 words")
        }
    }

    @Test func openIsAVerbAndTheRatesPlateANoun() {
        AppLocalization.$override.withValue(.russian) {
            #expect(loc("Open") == "Открыть")
            #expect(loc("Rate open") == "Открытие")
        }
        AppLocalization.$override.withValue(.english) {
            #expect(loc("Rate open") == "Open")
        }
    }

    @Test func aLanguageWithoutACatalogUsesThePackageBundle() {
        #expect(AppLocalization.bundle(for: "de") == Bundle.module)
        #expect(AppLocalization.bundle(for: nil) == Bundle.module)
        #expect(AppLocalization.bundle(for: "ru") != Bundle.module)
        #expect(AppLocalization.available.contains("ru") && AppLocalization.available.contains("en"))
    }

    /// What makes views redraw: `loc` reads the shared state, so whoever called it hears of a change.
    @Test func callersOfLocHearOfAChange() {
        let changes = OSAllocatedUnfairLock(initialState: 0)
        withObservationTracking {
            _ = loc("Settings")
        } onChange: {
            changes.withLock { $0 += 1 }
        }
        let settings = RegionalFormat.settings
        let languages = RegionalFormat.systemLanguages
        // The language already shown, named outright: nothing anyone sees changes, so the suites alongside are safe.
        let shown = AppLocalization.localization ?? "en"
        RegionalFormat.apply(settings, systemLanguages: (languages ?? [shown]) + ["x-test"])
        RegionalFormat.apply(settings, systemLanguages: languages)
        #expect(changes.withLock { $0 } == 1)
    }
}

@MainActor
@Suite(
    .enabled(if: AppLocalization.available.contains("ru")),
    .enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil)
)
struct LiveLanguageSnapshotTests {
    /// The same page drawn in both languages one after the other, in one run of the process.
    @Test(arguments: [AppLanguage.russian, .english], [true, false])
    func regionalSection(language: AppLanguage, dark: Bool) {
        AppLocalization.$override.withValue(language) {
            var settings = RegionalSettings()
            settings.language = language
            let view = RegionalSection(
                settings: .constant(settings),
                temperature: .constant(.celsius),
                runningLanguage: language
            )
            .environment(\.locale, Locale(identifier: language == .russian ? "ru_RU" : "en_US"))
            .padding(16)
            .frame(width: 560)
            snapshotPanel(view, name: language.rawValue, dark: dark)
        }
    }
}
