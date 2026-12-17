import AppKit
@testable import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

/// Nothing of Up Next is ever cut off: drawn with room to spare, the ink of every size stays inside the widget.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct UpNextFitTests {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Moscow") ?? .gmt
        calendar.firstWeekday = 2
        return calendar
    }()

    private static func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        let parts = DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute)
        return calendar.date(from: parts) ?? .distantPast
    }

    private static func event(_ title: String, _ start: Date, minutes: Int, place: String?) -> AgendaEvent {
        AgendaEvent(
            id: "\(title)-\(start.timeIntervalSince1970)",
            title: title,
            start: start,
            end: start.addingTimeInterval(Double(minutes) * 60),
            location: place
        )
    }

    /// Thursday 17 December, 15:17: two events today, the first within two hours, then one and two on the days
    /// after, with long Cyrillic titles and a second line on every row.
    private static let now = date(17, 15, 17)

    private static let stress: [AgendaEvent] = [
        event("Тренировка Ани", date(17, 17, 30), minutes: 60, place: nil),
        event("Программирование на Python и робототехника", date(17, 18, 10), minutes: 90, place: "N204"),
        event("Теория баз данных", date(18, 18, 10), minutes: 90, place: "Онлайн"),
        event("Введение в случайные процессы и статистика", date(19, 11, 10), minutes: 90, place: "По расписанию"),
        event("Пары Ани", date(19, 11, 10), minutes: 190, place: nil),
    ]

    /// The first and last rows of the picture with something drawn in them, or nil when it is empty.
    private func inkRows(
        of size: WidgetSize,
        snapshot: WidgetSnapshot,
        dark: Bool,
        room: CGFloat
    ) -> ClosedRange<Int>? {
        let spare: CGFloat = 120
        let view = UpNextWidget(
            size: size,
            snapshot: snapshot,
            now: Self.now,
            calendar: Self.calendar,
            locale: Locale(identifier: "en_US")
        )
        .padding(16)
        .frame(width: size.width, height: room, alignment: .topLeading)
        .frame(width: size.width, height: room + spare, alignment: .topLeading)
        .environment(\.colorScheme, dark ? .dark : .light)
        let host = NSHostingView(rootView: view)
        host.frame = CGRect(x: 0, y: 0, width: size.width, height: room + spare)
        host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return nil }
        host.cacheDisplay(in: host.bounds, to: rep)
        var first: Int?
        var last: Int?
        for y in 0 ..< rep.pixelsHigh {
            let inked = (0 ..< rep.pixelsWide).contains { (rep.colorAt(x: $0, y: y)?.alphaComponent ?? 0) > 0.05 }
            if inked {
                first = first ?? y
                last = y
            }
        }
        guard let first, let last else { return nil }
        let scale = Double(rep.pixelsHigh) / Double(room + spare)
        return Int(Double(first) / scale) ... Int(Double(last) / scale)
    }

    @Test(arguments: WidgetSize.allCases, [true, false])
    func contentStaysInsideTheWidget(size: WidgetSize, dark: Bool) throws {
        var snapshot = WidgetSnapshot(date: Self.now)
        snapshot.outlook = Self.stress
        let rows = try #require(inkRows(of: size, snapshot: snapshot, dark: dark, room: size.height))
        // 16 points are the margin the widget leaves around its content.
        #expect(rows.lowerBound >= 0)
        #expect(rows.upperBound < Int(size.height), "\(size) draws down to \(rows.upperBound) of \(size.height)")
    }

    @Test(arguments: [382.0, 350, 320, 290], [true, false])
    func largeFollowsTheRoomItHas(room: Double, dark: Bool) throws {
        var snapshot = WidgetSnapshot(date: Self.now)
        snapshot.outlook = Self.stress
        let rows = try #require(inkRows(of: .large, snapshot: snapshot, dark: dark, room: CGFloat(room)))
        #expect(rows.lowerBound >= 0)
        #expect(rows.upperBound < Int(room), "room \(room): drawn down to \(rows.upperBound)")
    }

    @Test(arguments: WidgetSize.allCases)
    func theOtherStatesFit(size: WidgetSize) throws {
        var call = WidgetSnapshot(date: Self.now)
        let start = Self.now.addingTimeInterval(-120)
        var meeting = Self.event("Design sync", start, minutes: 31, place: nil)
        meeting.callURL = URL(string: "https://meet.example.com/abc")
        call.outlook = [meeting] + Self.stress
        var locked = WidgetSnapshot(date: Self.now)
        locked.eventsAccess = .notAsked
        for snapshot in [call, locked] {
            let rows = try #require(inkRows(of: size, snapshot: snapshot, dark: true, room: size.height))
            #expect(rows.lowerBound >= 0)
            #expect(rows.upperBound < Int(size.height), "\(size) draws down to \(rows.upperBound)")
        }
    }
}
