import Foundation
@testable import GlassWorkCore
@testable import GlassWorkUI
import Testing

/// The text and selection logic behind the widgets, without drawing anything.
@MainActor
struct WidgetFormattingTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func english<Value>(_ body: () -> Value) -> Value {
        AppLocalization.$override.withValue(.english) { body() }
    }

    /// Titles that are names and stay the same in Russian.
    private static let untranslated: Set<WidgetKind> = [.git, .github, .githubActions, .timeMachine]

    @Test(.enabled(if: AppLocalization.available.contains("ru")), arguments: WidgetKind.allCases)
    func everyTitleIsTranslated(kind: WidgetKind) {
        let title = AppLocalization.$override.withValue(.russian) { kind.title }
        #expect(!title.isEmpty)
        if !Self.untranslated.contains(kind) {
            #expect(title.contains { ("а" ... "я").contains($0.lowercased()) }, "\(kind): \(title)")
        }
    }

    @Test func onlyComputedWidgetsHideTheirAge() {
        let ageless = WidgetKind.allCases.filter { !$0.showsSnapshotAge }
        #expect(Set(ageless) == [
            .digitalClock, .modularClock, .calendarMonth, .yearInDots, .moon, .clock, .numeralsClock,
            .minimalClock, .flipClock, .weekend, .progress, .weather, .rates,
        ])
    }

    @Test func sizesAreTheDesignSizes() {
        #expect(WidgetSize.allCases.map(\.width) == [170, 364, 364, 760])
        #expect(WidgetSize.allCases.map(\.height) == [170, 170, 382, 382])
    }

    @Test(arguments: [
        (0.0, "Updated 0 min ago"), (-60, "Updated 0 min ago"), (59 * 60, "Updated 59 min ago"),
        (60 * 60, "Updated 1 hr ago"), (23 * 3600, "Updated 23 hr ago"), (48 * 3600, "Updated 2 d ago"),
    ] as [(Double, String)])
    func staleAge(seconds: Double, expected: String) {
        #expect(english { SnapshotAge.text(now.addingTimeInterval(-seconds), at: now) } == expected)
    }

    @Test(arguments: [
        (0.0, "0:00"), (9.9, "0:09"), (60, "1:00"), (3599, "59:59"), (3600, "1:00:00"), (36061, "10:01:01"),
    ])
    func playbackTime(seconds: Double, expected: String) {
        #expect(PlaybackTime.text(seconds) == expected)
    }

    @Test(arguments: [(0, "Today"), (1, "Tomorrow"), (-1, "Yesterday"), (5, "in 5 days"), (-4, "4 days ago")])
    func relativeDays(offset: Int, expected: String) throws {
        let date = try #require(Calendar.current.date(byAdding: .day, value: offset, to: now))
        #expect(english { RelativeDay(of: date, now: now).text } == expected)
    }

    @Test func queueRowsStayBetweenTwoAndSix() {
        #expect(NowPlayingWidget.queueRows(slack: WidgetSlack()) == 2)
        #expect(NowPlayingWidget.queueRows(slack: WidgetSlack(width: 0, height: -200)) == 2)
        #expect(NowPlayingWidget.queueRows(slack: WidgetSlack(width: 0, height: 40)) == 3)
        #expect(NowPlayingWidget.queueRows(slack: WidgetSlack(width: 0, height: 2000)) == 6)
    }

    @Test func networkTotalsNameBothDirections() {
        let day = NetworkDay(day: now, received: 3_000_000_000, sent: 0, peakDownload: 0)
        let text = english { NetworkWidget.totals(day) }
        #expect(text.hasPrefix("↓ "))
        #expect(text.contains(" · ↑ "))
        #expect(text.contains(Format.size(3_000_000_000)))
    }

    @Test func endpointsSayHowLongTheyHaveBeenInTheirState() {
        let day = english { EndpointsWidget.since(now.addingTimeInterval(-90000), isUp: true, now: now) }
        #expect(day.hasPrefix("Up ") && !day.hasPrefix("Up since"))
        #expect(english { EndpointsWidget.since(now.addingTimeInterval(-60), isUp: true, now: now) }
            .hasPrefix("Up since "))
        #expect(english { EndpointsWidget.since(now.addingTimeInterval(-90000), isUp: false, now: now) }
            .hasPrefix("Down since "))
    }

    @Test func captionsLeaveNoStraySeparators() {
        #expect(ClockPlace.joined("London", nil, "", "UTC+1") == "London · UTC+1")
        #expect(ClockPlace.joined(nil, "") == "")
    }

    @Test func workingHoursGoLowercaseInTheMiddleOfACaption() {
        english {
            #expect(ClockPlace.workingHoursText(true, opensCaption: true) == "Working hours")
            #expect(ClockPlace.workingHoursText(true, opensCaption: false) == "working hours")
            #expect(ClockPlace.workingHoursText(false, opensCaption: false) == "outside working hours")
        }
    }

    @Test(arguments: [
        ("Asia/Kolkata", "UTC+5:30"), ("Asia/Tokyo", "UTC+9"), ("America/Lima", "UTC−5"), ("UTC", "UTC+0"),
    ])
    func offsets(identifier: String, expected: String) throws {
        let zone = try #require(TimeZone(identifier: identifier))
        let place = ClockPlace(id: identifier, name: "Moscow", zone: zone)
        #expect(place.utcOffset(at: now) == expected)
        #expect(place.code == "MOS")
    }

    @Test(arguments: [("en_US", "3:05"), ("de_DE", "15:05")])
    func clockDigits(identifier: String, expected: String) throws {
        let zone = try #require(TimeZone(identifier: "UTC"))
        let date = try #require(ISO8601DateFormatter().date(from: "2026-11-02T15:05:00Z"))
        #expect(ClockPlace.digits(at: date, zone: zone, locale: Locale(identifier: identifier)) == expected)
    }

    @Test func thePrimaryCityIsTheChosenOne() {
        var snapshot = WidgetSnapshot(date: now)
        snapshot.everyday.cities = [
            WorldCity(name: "Tokyo", timeZone: "Asia/Tokyo"),
            WorldCity(name: "Lima", timeZone: "America/Lima"),
        ]
        #expect(ClockPlace.primary(snapshot).id == ClockPlace.local.id)
        var options = WorldClockOptions()
        options.primaryCityID = snapshot.everyday.cities[1].id
        snapshot.worldClockOptions = options
        #expect(ClockPlace.primary(snapshot).zone.identifier == "America/Lima")
        #expect(ClockPlace.list(snapshot).count == 3)
        #expect(ClockPlace.list(snapshot, includesLocal: false).count == 2)
    }
}
