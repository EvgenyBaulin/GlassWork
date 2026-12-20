import AppKit
@testable import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

/// The shared calendar settings section and the detailed Rates section, in both languages and both themes.
/// Pixel snapshots depend on the exact macOS and Xcode version, so they run locally only.
@MainActor
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct CalendarRatesSettingsSnapshotTests {
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func page(_ content: some View, dark: Bool, russian: Bool) -> some View {
        content
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
            .frame(width: 680, alignment: .top)
            .background {
                ZStack {
                    SetupWallpaper(angle: 135.80693)
                    MainChrome.windowFill
                }
            }
            .environment(\.locale, Locale(identifier: russian ? "ru_RU" : "en_US"))
            .environment(\.colorScheme, dark ? .dark : .light)
    }

    func calendarSnapshot(dark: Bool, russian: Bool) {
        let calendars = [
            CalendarChoice(id: "work", title: "Work", account: "iCloud", color: "#3B82F6"),
            CalendarChoice(id: "home", title: "Home", account: "iCloud", color: "#F59E0B"),
            CalendarChoice(id: "team", title: "Team", account: "Google", color: "#30A46C"),
            CalendarChoice(id: "birthdays", title: "Birthdays", account: "Other", color: "#E5484D", isBirthdays: true),
        ]
        let values = [
            ItemOption.hiddenCalendars: "home", "hideTentative": "true", ItemOption.calendarWindowHours: "8",
        ]
        AppLocalization.$override.withValue(russian ? .russian : .english) {
            let content = CalendarSettingsContent(access: .granted, calendars: calendars, values: .constant(values))
            snapshotPanel(
                page(content, dark: dark, russian: russian),
                name: "calendar-\(russian ? "ru" : "en")", dark: dark, testName: "calendar"
            )
        }
    }

    func ratesSnapshot(dark: Bool, russian: Bool) {
        var settings = RatesSettings()
        settings.pairs = [
            RatePair(base: "EUR", quote: "RUB"), RatePair(base: "USD", quote: "RUB"),
            RatePair(base: "EUR", quote: "USD"),
        ]
        settings.barPair = RatePair(base: "EUR", quote: "RUB")
        settings.changeMode = .absolute
        settings.sparklinePeriod = .day
        settings.decimalPlaces = 4
        let snapshot = RatesSnapshot(quotes: [], updatedAt: Self.now)
        AppLocalization.$override.withValue(russian ? .russian : .english) {
            let content = RatesSettingsContent(
                settings: .constant(settings), snapshot: snapshot,
                locale: Locale(identifier: russian ? "ru_RU" : "en_US")
            )
            snapshotPanel(
                page(content, dark: dark, russian: russian),
                name: "rates-detail-\(russian ? "ru" : "en")", dark: dark, testName: "rates-detail"
            )
        }
    }

    @Test(arguments: [true, false])
    func calendar(dark: Bool) { calendarSnapshot(dark: dark, russian: false) }

    @Test(arguments: [true, false])
    func ratesDetail(dark: Bool) { ratesSnapshot(dark: dark, russian: false) }
}

@MainActor
@Suite(
    .serialized,
    .enabled(if: AppLocalization.available.contains("ru")),
    .enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil)
)
struct CalendarRatesSettingsRussianSnapshotTests {
    @Test(arguments: [true, false])
    func calendar(dark: Bool) { CalendarRatesSettingsSnapshotTests().calendarSnapshot(dark: dark, russian: true) }

    @Test(arguments: [true, false])
    func ratesDetail(dark: Bool) { CalendarRatesSettingsSnapshotTests().ratesSnapshot(dark: dark, russian: true) }
}
