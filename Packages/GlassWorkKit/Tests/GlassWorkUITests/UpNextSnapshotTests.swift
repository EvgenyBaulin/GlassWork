import AppKit
@testable import GlassWorkCore
@testable import GlassWorkUI
import SnapshotTesting
import SwiftUI
import Testing

/// Up Next in every size and both appearances, with a fixed date, time zone and language. Pixel snapshots run
/// locally only.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct UpNextSnapshotTests {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Moscow") ?? .gmt
        calendar.firstWeekday = 2
        return calendar
    }()

    private static let locale = Locale(identifier: "en_US")

    private static func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        let parts = DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute)
        return calendar.date(from: parts) ?? .distantPast
    }

    /// Monday 2 November, 16:21.
    private static let now = date(2, 16, 21)

    private static let call = URL(string: "https://meet.google.com/abc-defg-hij")

    private static func event(
        _ title: String,
        _ start: Date,
        minutes: Int,
        color: String,
        place: String? = nil,
        call: Bool = false
    ) -> AgendaEvent {
        AgendaEvent(
            id: "\(title)-\(start.timeIntervalSince1970)",
            title: title,
            start: start,
            end: start.addingTimeInterval(Double(minutes) * 60),
            calendarColor: color,
            location: place,
            callURL: call ? Self.call : nil
        )
    }

    private static let today = [
        event("Standup", date(2, 9, 30), minutes: 15, color: "#3B82F6", call: true),
        event("Lunch with Mark", date(2, 12, 30), minutes: 30, color: "#5BD45F", place: "Corner café"),
        event("Yoga", date(2, 18, 30), minutes: 60, color: "#6EC6E0"),
        event("Call with Anna", date(2, 19, 45), minutes: 30, color: "#A855F7", call: true),
        event("Evening walk", date(2, 21, 0), minutes: 45, color: "#5BD45F"),
    ]

    private static let tomorrow = [
        event("Standup", date(3, 9, 30), minutes: 15, color: "#3B82F6", call: true),
        event("Dentist", date(3, 11, 0), minutes: 45, color: "#F59E0B", place: "Dr. Ivanova"),
        event("Sprint planning", date(3, 14, 0), minutes: 60, color: "#3B82F6", call: true),
        event("Dinner with Kate", date(3, 19, 0), minutes: 60, color: "#EC4899", place: "Home"),
    ]

    /// Fourteen events in the week of 9 to 15 November.
    private static let nextWeek = (0 ..< 14).map {
        event("Next \($0)", date(9 + $0 / 2, 9 + $0 % 2 * 3), minutes: 30, color: "#3B82F6")
    }

    enum Scene: String, CaseIterable {
        case standard, noEventsToday, allPast, noEventsAtAll, overflow, callStarting, needsPermission
        /// Location and call links hidden, a one-hour look-ahead window.
        case configured
    }

    private func snapshot(_ scene: Scene) -> (WidgetSnapshot, Date) {
        var snapshot = WidgetSnapshot(date: Self.now)
        var now = Self.now
        switch scene {
        case .standard:
            snapshot.outlook = Self.today + Self.tomorrow + Self.nextWeek
        case .noEventsToday:
            snapshot.outlook = Self.tomorrow + Self.nextWeek
        case .allPast:
            snapshot.outlook = Self.today + Self.tomorrow + Self.nextWeek
            now = Self.date(2, 22, 30)
        case .noEventsAtAll:
            snapshot.outlook = []
        case .overflow:
            let busy = (0 ..< 12).map {
                Self.event("Meeting \($0)", Self.date(2, 8 + $0), minutes: 30, color: "#A855F7")
            }
            let later = (0 ..< 3).map {
                Self.event("Wednesday \($0)", Self.date(4, 9 + $0), minutes: 30, color: "#F59E0B")
            }
            snapshot.outlook = busy + Self.tomorrow + later
        case .callStarting:
            let call = Self.event("Design sync", Self.date(2, 16, 19), minutes: 31, color: "#3B82F6", call: true)
            snapshot.outlook = [call] + Self.today.suffix(2) + Self.tomorrow
        case .needsPermission:
            snapshot.eventsAccess = .notAsked
        case .configured:
            snapshot.outlook = Self.today + Self.tomorrow + Self.nextWeek
            snapshot.calendarOptions = CalendarOptions(options: [
                "showLocation": "false", "showCallLink": "false", ItemOption.calendarWindowHours: "24",
            ])
        }
        return (snapshot, now)
    }

    private func check(_ scene: Scene, size: WidgetSize, dark: Bool) {
        let (snapshot, now) = snapshot(scene)
        let view = UpNextWidget(
            size: size,
            snapshot: snapshot,
            now: now,
            calendar: Self.calendar,
            locale: Self.locale
        )
        .padding(16)
        .frame(width: size.width, height: size.height)
        .background(dark ? Color(red: 0.13, green: 0.12, blue: 0.19) : Color(red: 0.93, green: 0.92, blue: 0.97))
        .environment(\.colorScheme, dark ? .dark : .light)
        let host = NSHostingView(rootView: view)
        host.frame = CGRect(x: 0, y: 0, width: size.width, height: size.height)
        host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let record = ProcessInfo.processInfo.environment["GW_RECORD_SNAPSHOTS"] != nil
        withSnapshotTesting(record: record ? .all : .missing) {
            assertSnapshot(
                of: host,
                as: .image(precision: 0.98),
                named: "\(scene.rawValue)-\(size.rawValue)-\(dark ? "dark" : "light")",
                testName: "upNext"
            )
        }
    }

    @Test(arguments: WidgetSize.allCases)
    func defaultDay(size: WidgetSize) {
        check(.standard, size: size, dark: true)
        check(.standard, size: size, dark: false)
    }

    @Test(arguments: WidgetSize.allCases)
    func otherDays(size: WidgetSize) {
        for scene in Scene.allCases where scene != .standard {
            check(scene, size: size, dark: true)
        }
    }

    @Test(arguments: [Scene.callStarting, .needsPermission], WidgetSize.allCases)
    func lightStates(scene: Scene, size: WidgetSize) {
        check(scene, size: size, dark: false)
    }
}
