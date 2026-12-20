import AppKit
@testable import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

@MainActor
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct ConfiguredWidgetSnapshotTests {
    private static let now = sampleNow
    private nonisolated static let kinds: [WidgetKind] = [
        .upNext, .todayAtAGlance, .calendarMonth, .rates, .weather,
        .clock, .numeralsClock, .minimalClock, .flipClock,
    ]

    private func configured(_ kind: WidgetKind) -> WidgetSnapshot {
        var snapshot = DataSamples.weather
        let rates = sampleRates()
        var settings = RatesSettings()
        settings.pairs = rates.quotes.map(\.pair)
        snapshot.rates = WidgetRates(quotes: rates.quotes, updatedAt: rates.updatedAt, settings: settings)
        snapshot.everyday.cities = [
            WorldCity(name: "London", timeZone: "Europe/London"),
            WorldCity(name: "Tokyo", timeZone: "Asia/Tokyo"),
        ]
        let work = CalendarChoice(id: "work", title: "Work", account: "iCloud", color: "#3070FF")
        let home = CalendarChoice(id: "home", title: "Home", account: "Google", color: "#FF7030")
        var data = WidgetInstanceData()
        data.calendars = [work, home]
        data.loadedCalendarIDs = ["work", "home"]
        data.weatherPlaces = snapshot.weather?.reports.map(\.place) ?? []
        data.calendarEvents = [
            AgendaEvent(
                id: "weekend", title: "Weekend plans", start: Self.now.addingTimeInterval(2 * 86400),
                end: Self.now.addingTimeInterval(2 * 86400 + 3600), calendarColor: home.color, calendarID: "home"
            ),
            AgendaEvent(
                id: "work", title: "Team meeting", start: Self.now.addingTimeInterval(900),
                end: Self.now.addingTimeInterval(2700), calendarColor: work.color, calendarID: "work"
            ),
            AgendaEvent(
                id: "home", title: "Evening walk", start: Self.now.addingTimeInterval(1800),
                end: Self.now.addingTimeInterval(5400), calendarColor: home.color, location: "Park", calendarID: "home"
            ),
        ]
        snapshot.instanceData = data
        snapshot.calendarOptions = CalendarOptions(options: [ItemOption.hiddenCalendars: "home"])
        snapshot.events = data.calendarEvents.filter { $0.calendarID == "work" }
        snapshot.outlook = snapshot.events
        var selection = WidgetInstanceSelection()
        switch kind {
        case .rates:
            selection.pairIDs = Array(settings.pairs.suffix(1)).map(\.id)
            selection.period = .day
        case .weather:
            selection.weatherCityID = data.weatherPlaces.last?.id
        case .clock, .numeralsClock, .minimalClock, .flipClock:
            selection.clockCityIDs = ["Asia/Tokyo"]
        default:
            selection.calendarIDs = ["home"]
        }
        return selection.project(snapshot, at: Self.now, kind: kind)
    }

    @Test func selectedMainClockUsesTheCityDateAcrossMidnight() throws {
        let now = try #require(ISO8601DateFormatter().date(from: "2026-03-08T23:30:00Z"))
        var snapshot = WidgetSnapshot(date: now)
        snapshot.everyday.cities = [WorldCity(name: "Tokyo", timeZone: "Asia/Tokyo")]
        var selection = WidgetInstanceSelection()
        selection.clockCityIDs = ["Asia/Tokyo"]
        let projected = selection.project(snapshot, at: now)
        let context = TimeContext(size: .medium, snapshot: projected, now: now, showsSeconds: false)
        #expect(context.local.hour == 8)
        let style = Date.FormatStyle().day(.twoDigits).locale(Locale(identifier: "en_US"))
        #expect(context.date(style) == "09")
        #expect(ClockPlace.primary(projected).name == "Tokyo")
        #expect(ClockPlace.list(projected).map(\.id) == ["Asia/Tokyo"])
        #expect(ClockPlace.primary(snapshot).id == "local")
    }

    @Test(arguments: kinds, [true, false])
    func configured(kind: WidgetKind, dark: Bool) {
        let previous = RegionalFormat.settings
        defer { RegionalFormat.apply(previous) }
        for language in [AppLanguage.english, .russian] {
            var regional = RegionalSettings()
            regional.language = language
            RegionalFormat.apply(regional)
            AppLocalization.$override.withValue(language) {
                widgetSnapshot(
                    WidgetFace(
                        kind: kind,
                        size: .medium,
                        snapshot: configured(kind),
                        now: Self.now,
                        showsSeconds: false
                    )
                    .environment(\.locale, Locale(identifier: language == .russian ? "ru_RU" : "en_US")),
                    size: .medium, dark: dark,
                    named: "\(kind.rawValue)-\(language == .russian ? "ru" : "en")-\(dark ? "dark" : "light")"
                )
            }
        }
    }
}
