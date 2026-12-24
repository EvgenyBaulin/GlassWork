import Foundation
@testable import GlassWorkCore
@testable import GlassWorkUI
import Testing

@MainActor
@Suite(.serialized)
struct TaskWeatherClockConsumerTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func featureSettingsAreReachableFromGallery() {
        #expect(WidgetKind.todo.sharedSettingsModule == .todos)
        #expect(WidgetKind.weather.sharedSettingsModule == .weather)
        for kind in [WidgetKind.clock, .numeralsClock, .minimalClock, .flipClock, .digitalClock, .modularClock] {
            #expect(kind.sharedSettingsModule == .worldClocks)
            #expect(kind.hasWidgetOptions)
        }
        #expect(WidgetKind.todo.hasWidgetOptions)
        #expect(WidgetKind.weather.hasWidgetOptions)
    }

    @Test func everyClockUsesChosenCityLabelsAndIndependentFormat() {
        var snapshot = WidgetSnapshot(date: now)
        snapshot.everyday.cities = [WorldCity(name: "Tokyo", timeZone: "Asia/Tokyo")]
        var options = WorldClockOptions()
        options.primaryCityID = "Asia/Tokyo"
        options.labels["Asia/Tokyo"] = "Office"
        options.format = .twentyFourHour
        options.seconds = .hide
        snapshot.worldClockOptions = options
        let place = ClockPlace.primary(snapshot)
        #expect(place.name == "Office")
        #expect(place.zone.identifier == "Asia/Tokyo")
        #expect(place.timeText(at: now) == options.timeText(at: now, zone: place.zone))
        #expect(place.dayPeriod(at: now) == nil)
        options.showsLabels = false
        options.showsDate = false
        options.showsOffset = false
        snapshot.worldClockOptions = options
        let hidden = ClockPlace.primary(snapshot)
        #expect(hidden.name.isEmpty)
        #expect(hidden.utcOffset(at: now).isEmpty)
        #expect(hidden.caption(at: now).isEmpty)
        let context = TimeContext(size: .medium, snapshot: snapshot, now: now, showsSeconds: true)
        #expect(!context.displaysSeconds)
        #expect(context.longDate.isEmpty)
        #expect(context.weekAndDay.isEmpty)
    }

    @Test(arguments: [TimeFormat.twelveHour, .twentyFourHour])
    func clockConsumersRespectBothFormats(format: TimeFormat) throws {
        let instant = try #require(ISO8601DateFormatter().date(from: "2026-03-08T15:30:00Z"))
        let city = WorldCity(name: "London", timeZone: "Europe/London")
        let options = WorldClockOptions(options: ["clockFormat": format.rawValue, "clockPrimaryCity": city.id])
        var snapshot = WidgetSnapshot(date: instant)
        snapshot.everyday.cities = [city]
        snapshot.worldClockOptions = options
        let projected = WidgetInstanceSelection().project(snapshot, at: instant, kind: .clock)
        let place = ClockPlace.primary(projected)
        let expected = options.timeText(at: instant, zone: city.localOrZone)
        #expect(place.timeText(at: instant) == expected)
        #expect(place.digits(at: instant).hasPrefix(format == .twelveHour ? "3" : "15"))
        #expect(place.digits(at: instant).hasSuffix("30"))
        #expect((place.dayPeriod(at: instant) != nil) == (format == .twelveHour))
        #expect(ItemContent.worldClocks([city], at: instant, options: options.values).figure == expected)
        #expect(WorldClocksPanel.formatSource(now: instant, options: options)
            .contains(format == .twelveHour ? loc("12-hour") : loc("24-hour")))
        let context = TimeContext(size: .medium, snapshot: projected, now: instant, showsSeconds: false)
        #expect(context.clockOptions.format == format)
    }

    @Test(arguments: ["en_US", "en_GB", "ru_RU"])
    func clockDigitsDoNotPadTheTwelveHourClock(identifier: String) throws {
        let instant = try #require(ISO8601DateFormatter().date(from: "2026-03-08T15:30:00Z"))
        var components = Locale.Components(identifier: identifier)
        components.hourCycle = .oneToTwelve
        #expect(ClockPlace.digits(at: instant, zone: .gmt, locale: Locale(components: components)) == "3:30")
        components.hourCycle = .zeroToTwentyThree
        #expect(ClockPlace.digits(at: instant, zone: .gmt, locale: Locale(components: components)) == "15:30")
    }

    @Test(arguments: [true, false])
    func clockCaptionUsesSentenceCase(working: Bool) {
        AppLocalization.$override.withValue(.english) {
            var options = WorldClockOptions()
            options.showsDate = true
            options.showsOffset = false
            options.showsWorkingHours = true
            options.workStart = working ? 0 : 1
            options.workEnd = working ? 23 : 1
            let place = ClockPlace(id: "test", name: "Test", zone: .gmt, options: options)
            #expect(place.caption(at: now) == "Today, " + (working ? "working hours" : "outside working hours"))
        }
        if AppLocalization.available.contains("ru") {
            AppLocalization.$override.withValue(.russian) {
                var options = WorldClockOptions()
                options.showsDate = true
                options.showsOffset = false
                options.showsWorkingHours = true
                options.workStart = working ? 0 : 1
                options.workEnd = working ? 23 : 1
                let place = ClockPlace(id: "test", name: "Test", zone: .gmt, options: options)
                #expect(place.caption(at: now) == "Сегодня, " + (working ? "рабочие часы" : "вне рабочих часов"))
            }
        }
    }

    @Test(.enabled(if: AppLocalization.available.contains("ru")))
    func clockDatesAreWrittenInTheAppLanguage() {
        let snapshot = WidgetSnapshot(date: now)
        let context = TimeContext(size: .medium, snapshot: snapshot, now: now, showsSeconds: false)
        AppLocalization.$override.withValue(.russian) {
            #expect(context.longDate.range(of: "\\p{Cyrillic}", options: .regularExpression) != nil)
        }
        AppLocalization.$override.withValue(.english) {
            #expect(context.longDate.range(of: "\\p{Cyrillic}", options: .regularExpression) == nil)
        }
    }

    @Test func hiddenCaptionPartsLeaveNoSeparator() {
        #expect(ClockPlace.joined("", "UTC+9") == "UTC+9")
        #expect(ClockPlace.joined("Tokyo", "") == "Tokyo")
        #expect(ClockPlace.joined("Tokyo", nil, "UTC+9") == "Tokyo · UTC+9")
        #expect(ClockPlace.joined("", nil).isEmpty)
    }

    @Test(
        .enabled(if: AppLocalization.available.contains("ru")),
        .enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil),
        arguments: [true, false]
    )
    func digitalClockWithoutLabelsInRussian(dark: Bool) {
        var snapshot = WidgetSnapshot(date: now)
        snapshot.worldClockOptions = WorldClockOptions(options: [
            "clockShowLabels": "false", "clockFormat": "twentyFourHour", "clockPrimaryCity": "Asia/Tokyo",
        ])
        snapshot.everyday.cities = [WorldCity(name: "Tokyo", timeZone: "Asia/Tokyo")]
        AppLocalization.$override.withValue(.russian) {
            widgetSnapshot(
                WidgetFace(kind: .digitalClock, size: .medium, snapshot: snapshot, now: now, showsSeconds: false),
                size: .medium, dark: dark, named: "digital-ru-\(dark ? "dark" : "light")"
            )
        }
    }

    @Test func configuredClockDatesUseCityTimeAcrossMidnightAndHandleMissingCity() throws {
        let instant = try #require(ISO8601DateFormatter().date(from: "2026-03-08T23:30:00Z"))
        var snapshot = WidgetSnapshot(date: instant)
        snapshot.everyday.cities = [WorldCity(name: "Tokyo", timeZone: "Asia/Tokyo")]
        snapshot.worldClockOptions = WorldClockOptions(options: ["clockPrimaryCity": "Asia/Tokyo"])
        let context = TimeContext(size: .small, snapshot: snapshot, now: instant, showsSeconds: false)
        #expect(context.local.hour == 8)
        #expect(context.date(.dateTime.day(.twoDigits)) == "09")
        snapshot.worldClockOptions?.primaryCityID = "removed"
        #expect(ClockPlace.primary(snapshot).id == "local")
        snapshot.worldClockOptions?.primaryCityID = "Bad/Zone"
        snapshot.everyday.cities.append(WorldCity(name: "Bad", timeZone: "Bad/Zone"))
        #expect(ClockPlace.primary(snapshot).id == "local")
    }

    @Test func menuBarAndHubUseClockFormatAndPrimaryCity() {
        let cities = [
            WorldCity(name: "London", timeZone: "Europe/London"),
            WorldCity(name: "Tokyo", timeZone: "Asia/Tokyo"),
        ]
        let options = [
            "clockFormat": "twentyFourHour",
            "clockPrimaryCity": "Asia/Tokyo",
            "clockLabel:Asia/Tokyo": "Office",
        ]
        let content = ItemContent.worldClocks(cities, at: now, options: options)
        let settings = WorldClockOptions(options: options)
        #expect(content.figure == settings.timeText(at: now, zone: cities[1].localOrZone))
        #expect(content.detail?.contains("Office") == true)
        let hidden = ItemContent.worldClocks(cities, at: now, options: ["clockShowLabels": "false"])
        #expect(hidden.detail?.contains("Tokyo") == false)
        #expect(hidden.detail?.contains("London") == false)
    }

    @Test func weatherMenuHubDockAndIslandUseIndependentUnitsAndConfiguredCityOrder() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let cache = SnapshotStore(directory: folder)
        let reports = try #require(DataSamples.weather.weather?.reports)
        try cache.write(WeatherSnapshot(reports: Array(reports.reversed())), for: WeatherSnapshot.key)
        let weather = WeatherStore(store: cache)
        var settings = WeatherSettings()
        settings.places = reports.map(\.place)
        settings.options.temperature = .fahrenheit
        settings.options.hours = 3
        weather.apply(settings)
        let content = ItemContent.weather(weather)
        #expect(content.figure == settings.options.degrees(reports[0].current.temperature))
        #expect(content.values?.count == 3)
        #expect(content.values?.first == settings.options.temperatureValue(reports[0].hours[0].temperature))
        let monitor = SystemMonitor(weather: weather)
        let snapshot = monitor.widgetSnapshot(for: [.weather])
        #expect(snapshot.weather?.reports.map(\.id) == reports.map(\.id))
        #expect(snapshot.weatherOptions == settings.options)
        var selection = WidgetInstanceSelection()
        selection.weatherCityID = reports[1].id
        let configured = selection.project(snapshot, at: now, kind: .weather)
        #expect(configured.weather?.reports.first?.id == reports[1].id)
        #expect(configured.weatherOptions == settings.options)
        let input = IslandInput(monitor: monitor)
        #expect(IslandMiniReading.readings(from: input, now: now)[.weather]?.value == content.figure)
    }

    @Test func priorityAndSourceGroupsStayIndependentWhenTitlesMatch() {
        let items = [
            TodoItem(id: "1", title: "First", listName: "Tasks", listID: "work"),
            TodoItem(id: "2", title: "Second", listName: "Tasks", listID: "home"),
        ]
        #expect(TodoWidgetGroup.groups(of: items).map(\.id) == ["work", "home"])
        #expect(TodoGroup.groups(of: items).map(\.id) == ["work", "home"])
    }
}
