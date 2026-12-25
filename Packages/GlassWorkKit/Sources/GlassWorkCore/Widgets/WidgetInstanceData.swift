import Foundation

/// Options come from the app, never from a service queried by the extension.
public struct WidgetInstanceData: Codable, Sendable, Equatable {
    public static let eventLimit = 1024
    public static let eventsPerCalendar = 128
    public var calendars: [CalendarChoice] = []
    public var calendarEvents: [AgendaEvent] = []
    /// Distinguishes an empty calendar from a selection the app has not collected yet.
    public var loadedCalendarIDs: Set<String> = []
    public var weatherPlaces: [WeatherPlace] = []
    public var month: WidgetCalendarMonth?
    public var currentWeather: WeatherReport?
    public var hardware: HardwareInstanceData?
    public var containerStatus: String?
    public var containers: [DockerContainer]?
    public var servers: [DevServer]?
    public var github: WidgetGitHub?
    public var reviews: [PullRequest]?
    public var runs: [WorkflowRun]?
    public var simulators: [SimulatorDevice]?
    public var repositories: [GitRepository]?
    public var reminderLists: [CalendarChoice]?
    public var todoItems: [TodoItem]?
    public var loadedReminderListIDs: Set<String>?

    public init() {}

    /// Per-source and total caps bound the payload. Text from invitations is bounded as well.
    public static func boundedEvents(_ events: [AgendaEvent]) -> [AgendaEvent] {
        var counts: [String: Int] = [:]
        return Array(
            events.sorted { ($0.start, $0.calendarID ?? "", $0.id) < ($1.start, $1.calendarID ?? "", $1.id) }
                .filter { event in
                    let key = event.calendarID ?? ""
                    counts[key, default: 0] += 1
                    return counts[key, default: 0] <= eventsPerCalendar
                }.prefix(eventLimit)
        ).map { event in
            var result = event
            result.title = String(event.title.prefix(512))
            result.location = event.location.map { String($0.prefix(256)) }
            if (event.callURL?.absoluteString.count ?? 0) > 1024 { result.callURL = nil }
            return result
        }
    }
}

/// Month markers need neither invitation text nor a copy of every past event.
public struct WidgetCalendarMonth: Codable, Sendable, Equatable {
    public var interval: DateInterval
    public var daysByCalendar: [String: Set<Int>]

    public init(events: [AgendaEvent], month: Date, calendar: Calendar = .current) {
        interval = calendar.dateInterval(of: .month, for: month) ?? DateInterval(start: month, duration: 0)
        daysByCalendar = Dictionary(grouping: events, by: { $0.calendarID ?? "" }).mapValues {
            WidgetInstanceSelection.eventDays($0, in: month, calendar: calendar)
        }
    }

    public func days(for identifiers: Set<String>, at date: Date) -> Set<Int>? {
        guard date >= interval.start, date < interval.end else { return nil }
        return identifiers.reduce(into: Set<Int>()) { $0.formUnion(daysByCalendar[$1] ?? []) }
    }
}

/// Nil or empty choices inherit the app's selection. A disappeared source also inherits it as a whole.
public struct WidgetInstanceSelection: Sendable, Equatable {
    public var hardware = HardwareWidgetSelection()
    public var containerStatus: String?
    public var containerIDs: [String] = []
    public var serverPorts: [String] = []
    public var remoteRepositoryIDs: [String] = []
    public var repositoryIDs: [String] = []
    public var usageToolIDs: [String] = []
    public var usageWindow: String?
    public var calendarIDs: [String] = []
    public var pairIDs: [String] = []
    public var period: RateHistoryPeriod?
    public var weatherCityID: Int?
    public var clockCityIDs: [String] = []
    public var todoListIDs: [String] = []
    public var todoFilter: TodoFilter?
    public var clockFormat: TimeFormat?
    public var clockShowsLabels: Bool?

    public init() {}

    public func project(_ source: WidgetSnapshot, at date: Date, kind: WidgetKind? = nil) -> WidgetSnapshot {
        var result = projectRepositories(projectDeveloper(projectUsage(source)))
        if !calendarIDs.isEmpty, let data = source.instanceData,
           Set(calendarIDs).isSubset(of: Set(data.calendars.map(\.id))),
           Set(calendarIDs).isSubset(of: data.loadedCalendarIDs)
        {
            let options = (source.calendarOptions ?? CalendarOptions())
                .selecting(Set(calendarIDs), among: data.calendars)
            result.calendarOptions = options
            result.outlook = options.apply(to: data.calendarEvents, at: date, limitsTime: kind != .calendarMonth)
            result.events = result.outlook ?? []
            if kind == .calendarMonth {
                result.calendarEventDays = data.month?.days(for: Set(calendarIDs), at: date)
                    ?? Self.eventDays(result.events, in: date)
            }
        }
        result = projectSharedMonth(result, at: date, kind: kind)
        result = projectTasks(result, at: date)
        if clockFormat != nil || clockShowsLabels != nil {
            var options = source.worldClockOptions ?? WorldClockOptions()
            if let clockFormat { options.format = clockFormat }
            if let clockShowsLabels { options.showsLabels = clockShowsLabels }
            result.worldClockOptions = options
        }
        if var rates = source.rates {
            if !pairIDs.isEmpty, Set(pairIDs).isSubset(of: Set(rates.settings?.pairs.map(\.id) ?? [])) {
                rates.quotes = pairIDs.compactMap { id in rates.quotes.first { $0.id == id } }
                rates.settings?.pairs = pairIDs.compactMap { id in source.rates?.settings?.pairs.first { $0.id == id } }
            }
            if let period {
                var settings = rates.settings ?? RatesSettings()
                settings.sparklinePeriod = period
                rates.settings = settings
            }
            result.rates = rates
        }
        if let weatherCityID, source.instanceData?.weatherPlaces.contains(where: { $0.id == weatherCityID }) == true,
           let report = (weatherCityID == WeatherPlace.currentLocationID ? source.instanceData?.currentWeather : nil)
           ?? source.weather?.reports.first(where: { $0.id == weatherCityID })
        {
            result.weather = WidgetWeather(reports: [report], isStale: source.weather?.isStale ?? false)
        }
        if !clockCityIDs.isEmpty, Set(clockCityIDs).isSubset(of: Set(source.everyday.cities.filter {
            TimeZone(identifier: $0.timeZone) != nil
        }.map(\.id))) {
            result.everyday.cities = clockCityIDs.compactMap { id in source.everyday.cities.first { $0.id == id } }
            result.usesSelectedClockCity = true
        }
        return hardware.project(result, at: date, kind: kind)
    }

    private func projectSharedMonth(
        _ source: WidgetSnapshot, at date: Date, kind: WidgetKind?
    ) -> WidgetSnapshot {
        guard kind == .calendarMonth, source.calendarEventDays == nil,
              let data = source.instanceData else { return source }
        var result = source
        let options = source.calendarOptions ?? CalendarOptions()
        let identifiers = Set(data.calendars.filter(options.shows).map(\.id))
        result.calendarEventDays = data.month?.days(for: identifiers, at: date)
            ?? Self.eventDays(options.monthEvents(data.calendarEvents, at: date), in: date)
        return result
    }

    private func projectRepositories(_ source: WidgetSnapshot) -> WidgetSnapshot {
        var result = source
        if !repositoryIDs.isEmpty,
           let rows = source.instanceData?.repositories ?? source.git?.repositories,
           Set(repositoryIDs).isSubset(of: Set(rows.map(\.path)))
        {
            result.git = .repositories(repositoryIDs.compactMap { id in rows.first { $0.path == id } })
            result.gitOptions = WidgetGitOptions(countsAs: source.gitOptions?.countsAs ?? .both)
            result.gitOptions?.repositoryOrder = repositoryIDs
        }
        return result
    }

    public static func eventDays(_ events: [AgendaEvent], in month: Date, calendar: Calendar = .current) -> Set<Int> {
        guard let interval = calendar.dateInterval(of: .month, for: month) else { return [] }
        var days: Set<Int> = []
        for event in events where event.end > interval.start && event.start < interval.end {
            var day = calendar.startOfDay(for: max(event.start, interval.start))
            let end = min(event.end, interval.end)
            while day < end {
                days.insert(calendar.component(.day, from: day))
                guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
                day = next
            }
        }
        return days
    }
}

/// Adds exact event boundaries between minute entries without asking WidgetKit for more timelines.
public enum WidgetInstanceTimeline {
    public static func dates(now: Date, events: [AgendaEvent] = [], calendar: Calendar = .current) -> [Date] {
        let minute = Date(timeIntervalSinceReferenceDate: floor(now.timeIntervalSinceReferenceDate / 60) * 60)
        let end = minute.addingTimeInterval(14 * 60)
        var dates = Set((0 ..< 15).map { minute.addingTimeInterval(Double($0) * 60) })
        dates.insert(now)
        for boundary in events.flatMap({ [$0.start, $0.end] }) where boundary > now && boundary < end {
            dates.insert(boundary)
        }
        if let midnight = calendar.dateInterval(of: .day, for: now)?.end, midnight < end {
            dates.insert(midnight)
        }
        return dates.sorted()
    }
}
