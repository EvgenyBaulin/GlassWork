import Foundation
@testable import GlassWorkCore
import Testing

struct SharedDataSettingsTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let usd = RatePair(base: "USD", quote: "RUB")
    private let eur = RatePair(base: "EUR", quote: "RUB")

    private func event(
        _ id: String = "work",
        allDay: Bool = false,
        declined: Bool = false,
        tentative: Bool = false,
        special: Bool = false,
        hours: Double = 1
    ) -> AgendaEvent {
        AgendaEvent(
            id: id,
            title: "Meeting",
            start: now.addingTimeInterval(hours * 3600),
            end: now.addingTimeInterval((hours + 1) * 3600),
            isAllDay: allDay,
            isDeclined: declined,
            location: "Room 4",
            callURL: URL(string: "https://meet.google.com/abc"),
            calendarID: id,
            isTentative: tentative,
            isSpecialCalendar: special
        )
    }

    @Test func legacyDefaults() throws {
        let rates = try JSONDecoder().decode(RatesSettings.self, from: Data("{}".utf8))
        #expect(rates.pairs == RatesSettings.defaultPairs)
        #expect(rates.changeMode == .automatic)
        #expect(rates.sparklinePeriod == .available)
        #expect(rates.decimalPlaces == nil)
        #expect(!rates.showsFlags)
        let options = CalendarOptions(options: [:])
        #expect(options.skipsAllDay && options.hidesDeclined && !options.hidesTentative)
        #expect(options.windowHours == 4 && options.showsLocation && options.showsCallLink)
        let old = Data("""
        {"id":"old","title":"Old","start":0,"end":3600,"isAllDay":false,
         "isDeclined":false,"calendarColor":"#3B82F6"}
        """.utf8)
        let oldEvent = try JSONDecoder().decode(AgendaEvent.self, from: old)
        #expect(oldEvent.calendarID == nil && oldEvent.isTentative == nil)
        let widget = try JSONDecoder().decode(WidgetRates.self, from: Data("{\"quotes\":[],\"isStale\":false}".utf8))
        #expect(widget.settings == nil)
    }

    @Test func calendarFiltering() {
        let options = CalendarOptions(options: [ItemOption.hiddenCalendars: "work,birthday"])
        #expect(options.apply(to: [event(), event("birthday", special: true)], at: now).isEmpty)
        let filtered = CalendarOptions(options: ["hideTentative": "true", "hideSpecialCalendars": "true"])
        #expect(filtered.apply(to: [
            event(allDay: true),
            event(declined: true),
            event(tentative: true),
            event("birthday", special: true),
            event(hours: 8),
            event(),
        ], at: now) == [event()])
        let permissive = CalendarOptions(options: [
            ItemOption.skipsAllDay: "false",
            "hideDeclined": "false",
            ItemOption.calendarWindowHours: "0",
        ])
        #expect(permissive.apply(to: [
            event(allDay: true),
            event(declined: true),
            event(tentative: true),
            event(hours: 25),
        ], at: now).count == 4)
        let privateFields = CalendarOptions(options: ["showLocation": "false", "showCallLink": "false"])
        let visible = privateFields.apply(to: [event()], at: now).first
        #expect(visible?.location == nil && visible?.callURL == nil)
    }

    @Test func allCalendarsOffShowsNothing() {
        let options = CalendarOptions(options: [ItemOption.hiddenCalendars: "work,home"])
        #expect(options.apply(to: [event("work"), event("home")], at: now).isEmpty)
        #expect(CalendarOptions(options: [:]).apply(to: [event("work"), event("home")], at: now).count == 2)
    }

    @Test func accountSelectionAndBirthdays() {
        let work = CalendarChoice(id: "work", title: "Work", account: "Cloud", color: "#FF0000")
        let birthday = CalendarChoice(
            id: "birthday",
            title: "Birthdays",
            account: "Cloud",
            color: "#00FF00",
            isBirthdays: true
        )
        let holiday = CalendarChoice(
            id: "holiday",
            title: "Holidays",
            account: "Other",
            color: "#0000FF",
            isHolidays: true
        )
        #expect(!CalendarOptions().shows(birthday))
        #expect(CalendarOptions().shows(holiday))
        let filters = CalendarOptions(options: [ItemOption.hiddenCalendars: "", "hideSpecialCalendars": "true"])
        #expect(!filters.shows(birthday) && !filters.shows(holiday) && filters.shows(work))
        var values: [String: String] = [:]
        for calendar in [work, birthday] {
            values[ItemOption.hiddenCalendars] = CalendarOptions(options: values)
                .stored(after: calendar, isShown: false, among: [work, birthday])
        }
        #expect(!CalendarOptions(options: values).shows(work))
        #expect(!CalendarOptions(options: values).shows(birthday))
    }

    private func quote(_ pair: RatePair) -> RateQuote {
        RateQuote(
            pair: pair,
            source: .cbr,
            value: 81.4268,
            change: 0.126,
            history: (0 ... 10).map { RatePoint(
                date: now.addingTimeInterval(Double($0 - 10) * 86400),
                value: 80 + Double($0)
            ) },
            date: now
        )
    }

    @Test func orderFormattingAndReload() throws {
        var settings = RatesSettings()
        settings.pairs = [usd, eur]
        settings.move(from: IndexSet(integer: 1), to: 0)
        settings.decimalPlaces = 2
        settings.pairDecimals[eur.id] = 4
        settings.changeMode = .absolute
        settings.sparklinePeriod = .day
        let reloaded = try JSONDecoder().decode(RatesSettings.self, from: JSONEncoder().encode(settings))
        #expect(reloaded.pairs == [eur, usd])
        #expect(reloaded.ordered([quote(usd), quote(eur)]).map(\.pair) == [eur, usd])
        #expect(Format
            .exchangeRate(81.4268, digits: reloaded.digits(for: eur), locale: Locale(identifier: "en_US")) == "81.4268")
        #expect(reloaded.changeText(quote(usd), locale: Locale(identifier: "en_US")) == "+0.13")
        #expect(reloaded.history(of: quote(usd)).count == 2)
        settings.changeMode = .percent
        #expect(settings.changeText(quote(usd), locale: Locale(identifier: "en_US")) == "+0.2%")
        settings.changeMode = .hidden
        #expect(settings.changeText(quote(usd)) == nil)
    }

    @MainActor @Test func cacheOrderSurvivesReorder() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let cache = SnapshotStore(directory: folder)
        try cache.write(RatesSnapshot(quotes: [quote(usd), quote(eur)], updatedAt: now), for: RatesSnapshot.key)
        let store = RatesStore(store: cache)
        var settings = RatesSettings()
        settings.pairs = [eur, usd]
        store.apply(settings)
        #expect(store.snapshot.quotes.map(\.pair) == [eur, usd])
        #expect(RatesStore(store: cache).snapshot.quotes.map(\.pair) == [eur, usd])
    }

    @Test func unknownFieldsAndResetSurviveSave() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = SettingsFile(url: folder.appending(path: "settings.json"))
        let old = Data("""
        {"modules":[{"id":"calendar","mode":"menuBar","style":"figure","future":42,
        "options":{"hideTentative":"true","futureOption":"yes"}}],
        "rates":{"future":true,"pairs":[{"base":"USD","quote":"RUB","futurePair":7},
        {"base":"EUR","quote":"RUB","futurePair":8}],"barPair":{"base":"EUR","quote":"RUB"},
        "decimalPlaces":4,"pairDecimals":{"USD/RUB":4}}}
        """.utf8)
        try old.write(to: file.url)
        var loaded = try #require(try file.load())
        loaded.rates.move(eur, by: -1)
        loaded.rates.barPair = nil
        loaded.rates.decimalPlaces = nil
        loaded.rates.pairDecimals = [:]
        loaded.update(.calendar) { $0.options.removeValue(forKey: "hideTentative") }
        let saved = try file.save(loaded)
        let object = try #require(JSONSerialization.jsonObject(with: saved) as? [String: Any])
        let rates = try #require(object["rates"] as? [String: Any])
        let pairs = try #require(rates["pairs"] as? [[String: Any]])
        #expect(pairs[0]["futurePair"] as? Int == 8)
        #expect(rates["future"] as? Bool == true)
        let modules = try #require(object["modules"] as? [[String: Any]])
        let calendar = try #require(modules.first { $0["id"] as? String == "calendar" })
        #expect(calendar["future"] as? Int == 42)
        let options = try #require(calendar["options"] as? [String: String])
        #expect(options["futureOption"] == "yes")
        #expect(options["hideTentative"] == nil)
        let reloaded = try #require(try file.load())
        #expect(reloaded.rates.barPair == nil && reloaded.rates.decimalPlaces == nil)
        #expect(reloaded.rates.pairDecimals.isEmpty)
        #expect(reloaded.rates.pairs == [eur, usd])
    }
}
