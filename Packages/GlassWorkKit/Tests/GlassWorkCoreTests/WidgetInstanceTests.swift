import Foundation
@testable import GlassWorkCore
import Testing

struct WidgetInstanceTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let work = CalendarChoice(id: "work", title: "Work", account: "iCloud", color: "#3070FF")
    private let home = CalendarChoice(id: "home", title: "Home", account: "Google", color: "#FF7030")

    private var sample: WidgetSnapshot {
        var snapshot = WidgetSnapshot(date: now)
        snapshot.calendarOptions = CalendarOptions(options: [ItemOption.hiddenCalendars: "home"])
        var data = WidgetInstanceData()
        data.calendars = [work, home]
        data.loadedCalendarIDs = ["work", "home"]
        data.calendarEvents = [work, home].map { choice in
            AgendaEvent(
                id: choice.id, title: choice.title, start: now.addingTimeInterval(60),
                end: now.addingTimeInterval(3600), calendarID: choice.id
            )
        }
        snapshot.events = Array(data.calendarEvents.prefix(1))
        snapshot.outlook = snapshot.events
        let places = [
            WeatherPlace(id: 0, name: "Here", country: "", latitude: 0, longitude: 0),
            WeatherPlace(id: 42, name: "Tokyo", country: "Japan", latitude: 35, longitude: 139),
        ]
        data.weatherPlaces = places
        snapshot.instanceData = data
        snapshot.weather = WidgetWeather(reports: places.map { place in
            WeatherReport(
                place: place, timeZone: "Asia/Tokyo", fetchedAt: now,
                current: CurrentWeather(
                    temperature: Double(place.id), feelsLike: 10, humidity: 50, windSpeed: 3,
                    uvIndex: 1, condition: .clear, isDay: true
                ), hours: [], days: []
            )
        })
        var settings = RatesSettings()
        settings.pairs = [RatePair(base: "EUR", quote: "USD"), RatePair(base: "USD", quote: "RUB")]
        snapshot.rates = WidgetRates(quotes: settings.pairs.map { pair in
            RateQuote(pair: pair, source: .cbr, value: 80, change: 1, history: [
                RatePoint(date: now.addingTimeInterval(-172_800), value: 78),
                RatePoint(date: now, value: 80),
            ], date: now)
        }, settings: settings)
        snapshot.everyday.cities = [
            WorldCity(name: "London", timeZone: "Europe/London"),
            WorldCity(name: "Tokyo", timeZone: "Asia/Tokyo"),
        ]
        return snapshot
    }

    @Test(arguments: [WidgetKind.upNext, .todayAtAGlance, .calendarMonth])
    func calendarInstancesOverrideOnlyMembership(kind: WidgetKind) {
        let first = CalendarWidgetIntent()
        first.calendars = [WidgetCalendarEntity(work)]
        let second = CalendarWidgetIntent()
        second.calendars = [WidgetCalendarEntity(home)]
        let source = sample
        let firstEntry = first.selection.project(source, at: now, kind: kind)
        let secondEntry = second.selection.project(source, at: now, kind: kind)
        #expect(firstEntry.events.map(\.id) == ["work"])
        #expect(secondEntry.events.map(\.id) == ["home"])
        #expect(firstEntry != secondEntry)
        #expect(secondEntry.calendarOptions?.skipsAllDay == source.calendarOptions?.skipsAllDay)
        #expect(source.events.map(\.id) == ["work"])
    }

    @Test func ratesInstancesKeepFullHistoryForIndependentPeriods() throws {
        let source = sample
        let pairs = try #require(source.rates?.settings?.pairs)
        let first = RatesWidgetIntent()
        first.pairs = [WidgetRateEntity(pairs[0])]
        first.period = .day
        let second = RatesWidgetIntent()
        second.pairs = [WidgetRateEntity(pairs[1])]
        second.period = .week
        let firstEntry = first.selection.project(source, at: now)
        let secondEntry = second.selection.project(source, at: now)
        #expect(firstEntry.rates?.quotes.map(\.pair) == [pairs[0]])
        #expect(secondEntry.rates?.quotes.map(\.pair) == [pairs[1]])
        let firstQuote = try #require(firstEntry.rates?.quotes.first)
        let secondQuote = try #require(secondEntry.rates?.quotes.first)
        #expect(firstEntry.rates?.settings?.history(of: firstQuote).count == 1)
        #expect(secondEntry.rates?.settings?.history(of: secondQuote).count == 2)
        #expect(source.rates?.quotes.first?.history.count == 2)
        second.pairs = pairs.reversed().map(WidgetRateEntity.init)
        let ordered = second.selection.project(source, at: now).rates
        #expect(ordered?.settings?.ordered(ordered?.quotes ?? []).map(\.pair) == Array(pairs.reversed()))
    }

    @Test func weatherAndClockInstancesUseStableCityIDs() {
        let source = sample
        var first = WidgetInstanceSelection()
        first.weatherCityID = 0
        first.clockCityIDs = ["Europe/London"]
        var second = WidgetInstanceSelection()
        second.weatherCityID = 42
        second.clockCityIDs = ["Asia/Tokyo"]
        let firstEntry = first.project(source, at: now)
        let secondEntry = second.project(source, at: now)
        #expect(firstEntry.weather?.reports.map(\.id) == [0])
        #expect(secondEntry.weather?.reports.map(\.id) == [42])
        #expect(firstEntry.everyday.cities.map(\.id) == ["Europe/London"])
        #expect(secondEntry.everyday.cities.map(\.id) == ["Asia/Tokyo"])
        #expect(secondEntry.usesSelectedClockCity == true)
        #expect(WidgetInstanceSelection().project(source, at: now) == source)
    }

    @Test func currentLocationHasItsOwnDataAndDoesNotReplaceGlobalWeather() throws {
        var source = sample
        let report = try #require(source.weather?.reports.first)
        source.instanceData?.currentWeather = report
        source.weather?.reports.removeFirst()
        var selection = WidgetInstanceSelection()
        selection.weatherCityID = WeatherPlace.currentLocationID
        #expect(selection.project(source, at: now).weather?.reports.map(\.id) == [0])
        #expect(WidgetInstanceSelection().project(source, at: now).weather?.reports.map(\.id) == [42])
        let unnamed = WeatherPlace(id: 0, name: "", country: "", latitude: 1, longitude: 2)
        #expect(!WidgetWeatherEntity(unnamed).isUnavailable)
        #expect(WidgetWeatherEntity(unavailableID: 0).isUnavailable)
    }

    @Test func missingOrNotYetLoadedSourcesFallBackToGlobalSelection() {
        var selection = WidgetInstanceSelection()
        selection.calendarIDs = ["work", "removed"]
        selection.pairIDs = ["removed"]
        selection.weatherCityID = -1
        selection.clockCityIDs = ["removed"]
        #expect(selection.project(sample, at: now) == sample)
        var source = sample
        source.instanceData?.loadedCalendarIDs = []
        selection.calendarIDs = ["home"]
        #expect(selection.project(source, at: now) == source)
        source = sample
        source.weather?.reports = []
        selection.weatherCityID = 42
        #expect(selection.project(source, at: now).weather == source.weather)
        source.everyday.cities.append(WorldCity(name: "Unknown", timeZone: "Missing/Zone"))
        selection.clockCityIDs = ["Missing/Zone"]
        #expect(selection.project(source, at: now).everyday.cities == source.everyday.cities)
        #expect(selection.project(source, at: now).usesSelectedClockCity == nil)
    }

    @Test func oldSnapshotDecodesWithoutInstanceFields() throws {
        let encoded = try JSONEncoder().encode(sample)
        var object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        for key in ["instanceData", "calendarOptions", "calendarEventDays", "usesSelectedClockCity"] {
            object.removeValue(forKey: key)
        }
        let old = try JSONDecoder().decode(WidgetSnapshot.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(old.instanceData == nil)
        #expect(old.calendarOptions == nil)
        #expect(old.events.map(\.id) == ["work"])
        var selection = WidgetInstanceSelection()
        selection.calendarIDs = ["home"]
        #expect(selection.project(old, at: now) == old)
    }

    @Test func entityQueriesUseOnlySnapshotCatalogs() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = SnapshotStore(directory: directory)
        try store.write(sample, for: WidgetSnapshot.key)
        let calendars = try await WidgetCalendarQuery(store: store).suggestedEntities()
        #expect(calendars.map(\.id) == ["work", "home"])
        #expect(calendars.map(\.detail) == ["iCloud", "Google"])
        #expect(calendars.map(\.color) == [work.color, home.color])
        let resolved = try await WidgetCalendarQuery(store: store).entities(for: ["home", "removed", "work"])
        #expect(resolved.map(\.id) == ["home", "removed", "work"])
        let intent = CalendarWidgetIntent()
        intent.calendars = resolved
        #expect(intent.selection.project(sample, at: now) == sample)
        #expect(try await WidgetRateQuery(store: store).entities(for: ["removed"]).first?.id == "removed")
        #expect(try await WidgetWeatherQuery(store: store).entities(for: [-1]).first?.id == -1)
        #expect(try await WidgetClockQuery(store: store).entities(for: ["removed"]).first?.id == "removed")
        #expect(try await WidgetRateQuery(store: store).suggestedEntities().map(\.id) == ["EUR/USD", "USD/RUB"])
        #expect(try await WidgetWeatherQuery(store: store).suggestedEntities().map(\.id) == [0, 42])
        #expect(try await WidgetClockQuery(store: store).suggestedEntities().map(\.id) == [
            "Europe/London",
            "Asia/Tokyo",
        ])
        try FileManager.default.removeItem(at: directory)
        #expect(try await WidgetCalendarQuery(store: store).suggestedEntities().isEmpty)
    }

    @Test(arguments: ["2026-03-08T06:59:20Z", "2026-11-01T05:59:20Z"])
    func eventBoundariesAcrossDaylightSaving(instant: String) throws {
        let date = try #require(ISO8601DateFormatter().date(from: instant))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let start = date.addingTimeInterval(17)
        let end = date.addingTimeInterval(133)
        let event = AgendaEvent(id: "dst", title: "Meeting", start: start, end: end, calendarID: "home")
        var source = sample
        source.instanceData?.calendarEvents = [event]
        var selection = WidgetInstanceSelection()
        selection.calendarIDs = ["home"]
        let dates = WidgetInstanceTimeline.dates(now: date, events: [event], calendar: calendar)
        #expect(dates.contains(start))
        #expect(dates.contains(end))
        #expect(dates.last?.timeIntervalSince(dates[0]) == 840)
        let atStart = selection.project(source, at: start)
        let sections = AgendaSections(events: atStart.events, now: start, calendar: calendar)
        #expect(sections.today.remaining.first?.isInProgress == true)
        #expect(selection.project(source, at: end).events.isEmpty)
    }

    @Test func configuredMonthMarksSpanningEventsAndExcludesMidnightEnd() throws {
        let calendar = Calendar(identifier: .gregorian)
        let start = calendar.startOfDay(for: now)
        let end = try #require(calendar.date(byAdding: .day, value: 2, to: start))
        var source = sample
        source.instanceData?.calendarEvents = [
            AgendaEvent(id: "span", title: "Trip", start: start, end: end, calendarID: "home"),
        ]
        var selection = WidgetInstanceSelection()
        selection.calendarIDs = ["home"]
        let entry = selection.project(source, at: now, kind: .calendarMonth)
        #expect(entry.calendarEventDays?.contains(calendar.component(.day, from: start)) == true)
        #expect(entry.calendarEventDays?.contains(calendar.component(.day, from: end)) == false)
    }

    @Test func monthMarkersStayCompleteBeyondEventPayloadLimit() throws {
        let calendar = Calendar(identifier: .gregorian)
        let interval = try #require(calendar.dateInterval(of: .month, for: now))
        let events = (0 ..< 500).map { index in
            AgendaEvent(
                id: "\(index)", title: "Busy calendar",
                start: interval.start.addingTimeInterval(Double(index) * 3600),
                end: interval.start.addingTimeInterval(Double(index + 1) * 3600), calendarID: "home"
            )
        }
        let markers = WidgetCalendarMonth(events: events, month: now, calendar: calendar)
        #expect(markers.days(for: ["home"], at: now)?.contains(20) == true)
        #expect(markers.days(for: ["work"], at: now) == [])
        #expect(markers.days(for: ["home"], at: interval.end) == nil)
        #expect(try JSONEncoder().encode(markers).count < 512)
        var source = sample
        source.instanceData?.month = markers
        source.instanceData?.calendarEvents = []
        var selection = WidgetInstanceSelection()
        selection.calendarIDs = ["home"]
        #expect(selection.project(source, at: now, kind: .calendarMonth).calendarEventDays?.contains(20) == true)
    }

    @Test func boundedPayloadStillUsesSnapshotWriteGate() throws {
        let events = (0 ..< 2000).map { index in
            AgendaEvent(
                id: "\(index)", title: String(repeating: "x", count: 1000), start: now,
                end: now.addingTimeInterval(3600), calendarID: "\(index % 10)"
            )
        }
        let bounded = WidgetInstanceData.boundedEvents(events)
        #expect(bounded.count == WidgetInstanceData.eventLimit)
        #expect(bounded.allSatisfy { $0.title.count == 512 })
        #expect(try JSONEncoder().encode(bounded).count < 900_000)
        var snapshot = sample
        var gate = SnapshotWriteGate()
        gate.didWrite(snapshot, at: now)
        snapshot.date = now.addingTimeInterval(60)
        #expect(!gate.isNeeded(snapshot, at: now.addingTimeInterval(60)))
        snapshot.instanceData?.calendars.removeLast()
        #expect(gate.isNeeded(snapshot, at: now.addingTimeInterval(60)))
    }
}
