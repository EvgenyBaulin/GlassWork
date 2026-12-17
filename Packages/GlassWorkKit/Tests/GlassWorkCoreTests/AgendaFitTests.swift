import Foundation
@testable import GlassWorkCore
import Testing

/// The height budget of the Up Next list: whatever the events, what is chosen never stands taller than the room.
struct AgendaFitTests {
    private static let rowHeight = 46.0
    private static let headingHeight = 34.0

    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Moscow") ?? .gmt
        return calendar
    }()

    private static func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        let parts = DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute)
        return calendar.date(from: parts) ?? .distantPast
    }

    /// Thursday 17 December, 15:17. `today` events start at 16:00 on, so none is over; `later[i]` events fall on
    /// the day `i + 1` days after today.
    private static func sections(today: Int, later: [Int]) -> AgendaSections {
        func make(_ id: String, _ day: Int, _ index: Int) -> AgendaEvent {
            let start = date(day, 8 + index)
            return AgendaEvent(id: id, title: id, start: start, end: start.addingTimeInterval(1800))
        }
        var events = (0 ..< today).map { make("today\($0)", 17, 8 + $0) }
        for (offset, count) in later.enumerated() {
            events += (0 ..< count).map { make("day\(offset)-\($0)", 18 + offset, $0) }
        }
        return AgendaSections(events: events, now: date(17, 7), calendar: calendar)
    }

    private static func fit(_ sections: AgendaSections, _ height: Double) -> [AgendaDay] {
        sections.fitted(height: height, rowHeight: rowHeight, headingHeight: headingHeight)
    }

    private static let laterShapes: [[Int]] = [[], [1], [3], [1, 2], [2, 1, 3], [1, 1, 1], [4, 4, 4], [0, 2], [0, 0, 1]]

    @Test(arguments: [0, 1, 2, 3, 5, 8])
    func neverTallerThanTheRoom(today: Int) {
        for later in Self.laterShapes {
            let sections = Self.sections(today: today, later: later)
            for height in stride(from: 0.0, through: 420.0, by: 7) {
                let days = Self.fit(sections, height)
                let total = AgendaSections.height(
                    of: days,
                    rowHeight: Self.rowHeight,
                    headingHeight: Self.headingHeight
                )
                #expect(total <= height, "today \(today), later \(later), height \(height): \(total)")
                for day in days where day.offset > 0 {
                    #expect(!day.entries.isEmpty, "a heading without a row")
                }
            }
        }
    }

    @Test func theLargeWidgetKeepsTodayAndTheFollowingDays() {
        // Two events today, then one and two on the following days: all of it stands in the 310 under the header.
        let sections = Self.sections(today: 2, later: [1, 2])
        let days = Self.fit(sections, 310)
        #expect(days.map(\.entries.count) == [2, 1, 2])
        let total = AgendaSections.height(of: days, rowHeight: Self.rowHeight, headingHeight: Self.headingHeight)
        #expect(total == 298)
    }

    @Test func aShorterWidgetDropsWholeTrailingRows() {
        let sections = Self.sections(today: 2, later: [1, 2])
        let days = Self.fit(sections, 290)
        // Today 92, a heading and a row 80, and the next heading and a row 80 are 252; a second row would be 298.
        #expect(days.map(\.entries.count) == [2, 1, 1])
    }

    @Test func todayKeepsARowWhenTheRoomIsTight() {
        let sections = Self.sections(today: 3, later: [2])
        #expect(Self.fit(sections, 100).map(\.entries.count) == [2])
        #expect(Self.fit(sections, 130).map(\.entries.count) == [1, 1])
        #expect(Self.fit(sections, 45).isEmpty)
    }
}
