import Foundation
import GlassWorkCore
import os
import Testing

struct LiveLanguageTests {
    private let available = ["en", "ru"]

    @Test func aChosenLanguageWinsOverTheSystem() {
        #expect(AppLanguage.russian.localization(available: available, systemLanguages: ["en-US"]) == "ru")
        #expect(AppLanguage.english.localization(available: available, systemLanguages: ["ru-RU"]) == "en")
    }

    @Test func systemTakesTheFirstLanguageTheAppHas() {
        #expect(AppLanguage.system.localization(available: available, systemLanguages: ["ru-RU", "en-US"]) == "ru")
        #expect(AppLanguage.system.localization(available: available, systemLanguages: ["en-GB", "ru"]) == "en")
        #expect(AppLanguage.system.localization(available: available, systemLanguages: ["de-DE", "ru-RU"]) == "ru")
    }

    @Test func noLanguageInCommonFallsBackToEnglish() {
        #expect(AppLanguage.system.localization(available: available, systemLanguages: ["de-DE", "fr"]) == "en")
        #expect(AppLanguage.system.localization(available: ["ru", "en"], systemLanguages: []) == "en")
    }

    @Test func aLanguageTheAppLacksFollowsTheSystem() {
        #expect(AppLanguage.russian.localization(available: ["en"], systemLanguages: ["en-US"]) == "en")
    }

    @Test func aChosenLanguageKeepsTheRegion() {
        let base = Locale(identifier: "en_US")
        var settings = RegionalSettings()
        settings.language = .russian
        let locale = settings.locale(base: base)
        #expect(locale.language.languageCode == .russian)
        #expect(locale.region == .unitedStates)
    }

    @Test func systemLeavesTheLocaleAloneUnlessTheAppStartedInAnotherLanguage() {
        let base = Locale(identifier: "ru_RU")
        let settings = RegionalSettings()
        #expect(settings.locale(base: base) == base)
        #expect(settings.locale(base: base, systemLanguage: "ru-RU") == base)
        let switched = settings.locale(base: base, systemLanguage: "de-DE")
        #expect(switched.language.languageCode == .german)
        #expect(switched.region == .russia)
    }

    @Test func dateNamesFollowTheChosenLanguage() {
        var settings = RegionalSettings()
        settings.language = .russian
        let state = RegionalState(settings: settings, systemLanguages: ["en-US"])
        #expect(state.localization(available: available, launchChoice: "en") == "ru")
        #expect(state.calendar.locale?.language.languageCode == .russian)
        #expect(state.calendar.monthSymbols.first == "января")
        settings.language = .english
        state.apply(settings)
        #expect(state.calendar.monthSymbols.first == "January")
    }

    @Test func readersHearOfALanguageChange() {
        let state = RegionalState(settings: RegionalSettings(), systemLanguages: ["en-US"])
        #expect(state.localization(available: available, launchChoice: "ru") == "en")
        let changes = OSAllocatedUnfairLock(initialState: 0)
        func observe() {
            withObservationTracking {
                _ = state.localization(available: available, launchChoice: "en")
            } onChange: {
                changes.withLock { $0 += 1 }
            }
        }
        observe()
        state.apply(RegionalSettings())
        #expect(changes.withLock { $0 } == 0)
        var russian = RegionalSettings()
        russian.language = .russian
        state.apply(russian)
        #expect(changes.withLock { $0 } == 1)
        #expect(state.localization(available: available, launchChoice: "en") == "ru")
        observe()
        state.apply(russian, systemLanguages: ["ru-RU"])
        #expect(changes.withLock { $0 } == 2)
    }

    @Test func withoutTheSystemLanguagesSystemKeepsWhatTheProcessPicked() {
        let state = RegionalState()
        #expect(state.localization(available: available, launchChoice: "ru") == "ru")
        #expect(state.locale == Locale.current)
        state.apply(RegionalSettings(), systemLanguages: ["en-US"])
        #expect(state.localization(available: available, launchChoice: "ru") == "en")
    }
}
