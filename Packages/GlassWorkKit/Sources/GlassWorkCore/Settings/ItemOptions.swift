import Foundation

/// Reads `ModuleSettings.options`, falling back when an entry is missing.
public extension [String: String] {
    func flag(_ key: String, default fallback: Bool) -> Bool {
        self[key].map { $0 == "true" } ?? fallback
    }

    func number(_ key: String, default fallback: Int) -> Int {
        self[key].flatMap { Int($0) } ?? fallback
    }

    func choice<Choice: RawRepresentable>(_ key: String, default fallback: Choice) -> Choice
        where Choice.RawValue == String
    {
        self[key].flatMap(Choice.init(rawValue:)) ?? fallback
    }
}

/// Keys of the options the Settings rows write.
public enum ItemOption {
    public static let showsHistory = "showHistory"
    public static let showsBatteryState = "showBatteryState"
    public static let showsBatteryTime = "showBatteryTime"
    public static let showsBatteryHealth = "showBatteryHealth"
    public static let showsDeviceComponents = "showDeviceComponents"
    public static let hidesDisconnectedDevices = "hideDisconnectedDevices"
    public static let deviceOrder = "deviceOrder"
    public static let deviceWarningPrefix = "deviceWarning:"
    public static let seenDeviceIDs = "seenDeviceIDs"
    public static let deviceNamePrefix = "deviceName:"
    public static let excludedTopApps = "excludedTopApps"
    public static let pinnedTopApps = "pinnedTopApps"
    public static let topAppsProcesses = "topAppsProcesses"
    public static let normalizesCPU = "normalizeCPU"
    public static let appsSort = "appsSort"
    public static let appsHistoryMinutes = "appsHistoryMinutes"
    public static let appsShowsCPU = "appsShowsCPU"
    public static let appsShowsMemory = "appsShowsMemory"
    public static let appsShowsHistory = "appsShowsHistory"
    public static let showsGPU = "showGPU"
    public static let showsCPU = "showCPU"
    public static let showsMemory = "showMemory"
    public static let showsDisk = "showDisk"
    public static let splitsUserSystem = "splitUserSystem"
    public static let showsEfficiencyCores = "showECores"
    public static let topApps = "topApps"
    public static let samplingSeconds = "samplingSeconds"
    public static let slowsOnBattery = "slowsOnBattery"
    public static let highlightAbove = "highlightAbove"
    public static let memoryFigure = "showAs"
    public static let showsSwap = "showSwap"
    public static let colorsByPressure = "colourByPressure"
    public static let diskFigure = "diskShows"
    public static let rateUnit = "units"
    public static let networkDirection = "direction"
    public static let hideBelow = "hideBelow"
    public static let batteryFigure = "batteryShows"
    public static let hidesWhenFull = "hideWhenFull"
    public static let lowPercent = "lowPercent"
    public static let warnAbove = "warnAbove"
    public static let temperatureUnit = "temperatureUnit"
    public static let networkInterface = "interface"
    public static let gpuName = "gpu"
    public static let volumePath = "volume"
    public static let showsUnknownSensors = "unknownSensors"
    public static let showsSensorKeys = "showSensorKeys"
    public static let hiddenSensorGroups = "hiddenSensorGroups"
    public static let uptimeFormat = "uptimeFormat"
    public static let hiddenCalendars = "hiddenCalendars"
    public static let shelfCopiesFiles = "copyFiles"
    public static let shelfMaxItems = "maxItems"
    public static let shelfThumbnails = "thumbnails"
    public static let calendarWindowHours = "windowHours"
    public static let skipsAllDay = "skipAllDay"
    public static let titleLength = "titleLength"
    public static let includesAllDay = "includeAllDay"
    public static let warnMinutes = "warnMinutes"
    public static let showsFree = "showFree"
    public static let showsSeconds = "showSeconds"
    public static let showsTwoCities = "showTwoCities"
    public static let showsEveryTimer = "showEveryTimer"
    public static let timerPresets = "presets"
    public static let letsDisplaySleep = "letDisplaySleep"
    public static let keepAwakeMinutes = "defaultMinutes"
    public static let keepAwakeBatteryFloor = "batteryFloor"
    public static let keepAwakeWhileApps = "whileApps"
    /// Bundle identifiers, comma-separated: an identifier never holds a comma.
    public static let keepAwakeApps = "apps"
    public static let keepAwakeOnPower = "whileOnPower"
    public static let keepAwakeWhileAgents = "whileAgents"
    public static let keepAwakeWhileBuilding = "whileBuilding"
    public static let keepAwakeWhileDownloading = "whileDownloading"
    public static let timerSound = "sound"
    public static let timerNotifies = "notify"
    public static let ejectAsksFirst = "askBeforeEjectAll"
    public static let ejectIncludesImages = "includeDiskImages"
    public static let ejectIncludesNetwork = "includeNetworkVolumes"
    public static let ejectNever = "neverEject"
    public static let ejectHidesWhenEmpty = "hideWhenNothing"
    public static let countsServices = "countServices"
    public static let todoSort = "sort"
    public static let todoCompleted = "completed"
    public static let hiddenTodoLists = "hiddenLists"
    public static let todoGroupsByList = "groupByList"
    public static let todoDefaultFilter = "defaultFilter"
    public static let todoNewItemList = "newItemList"
    public static let todoCountMode = "countMode"
    public static let todoIncludesUndated = "includeUndated"
    public static let panelSize = "panelSize"
    public static let notesFont = "font"
    public static let hidesWhenDone = "hideWhenDone"
    public static let colourFormat = "copyAs"
    public static let colourUppercase = "uppercase"
    public static let colourHash = "includeHash"
    public static let colourLimit = "remember"
    public static let warnBelow = "warnBelow"
    public static let topAppsRanking = "topAppsWidgetRanking"
    public static let topAppsCount = "topAppsWidgetCount"
    public static let topAppsAverage = "topAppsWidgetAverage"
    public static let excludedDevices = "excludedDevices"
    public static let seenDevices = "seenDevices"
    public static let dateFigure = "dateFormat"
    public static let datePattern = "datePattern"
    public static let showsWeek = "showWeek"
    public static let weekNumbering = "weekNumbering"
    public static let dockerCount = "count"
    public static let onlyWhenConnected = "onlyWhenConnected"
    public static let greenWhenConnected = "greenWhenConnected"
    public static let warnMilliseconds = "warnMilliseconds"
    public static let weakSignal = "weakSignal"
    /// Wi-Fi panel: the row with noise and signal-to-noise ratio, for those who know what they are.
    public static let showsNoise = "showsNoise"
    public static let sunPlace = "place"
    public static let followsSun = "followSun"
    public static let sunShows = "shows"
    public static let graphMinutes = "graphMinutes"
    public static let overviewDisk = "overviewDisk"
    public static let overviewClick = "overviewClick"
}

public enum MemoryFigure: String, Sendable, CaseIterable {
    case share, gigabytes, pressure, shareAndSwap
}

public enum DiskFigure: String, Sendable, CaseIterable {
    case free, activity, both, freePercent
}

/// What the Disk part of the Overview figure reads.
public enum OverviewDisk: String, Sendable, CaseIterable {
    case used, free
}

/// What a click on the Overview item opens.
public enum OverviewClick: String, Sendable, CaseIterable {
    case panel, hub
}

public extension [String: String] {
    /// Minutes of history the menu bar graph of CPU and GPU draws: 1, 5 or 15.
    var graphSpan: TimeInterval {
        let minutes = number(ItemOption.graphMinutes, default: 1)
        return TimeInterval([1, 5, 15].contains(minutes) ? minutes : 1) * 60
    }
}

public enum RateUnit: String, Sendable, CaseIterable {
    case bytes, bits
}

public enum NetworkDirection: String, Sendable, CaseIterable {
    case both, download, upload
}

public enum BatteryFigure: String, Sendable, CaseIterable {
    case charge, timeLeft
}

public enum DockerCount: String, Sendable, CaseIterable {
    case running, all
}

public enum PanelSize: String, Codable, Sendable, CaseIterable {
    case small, medium, large

    /// Height of the text area in the Notes panel.
    public var noteHeight: Double {
        switch self {
        case .small: 120
        case .medium: 200
        case .large: 320
        }
    }
}

public enum NotesFont: String, Sendable, CaseIterable {
    case system, mono
}

public enum UptimeFormat: String, Sendable, CaseIterable {
    case compact, days, hours

    /// `76:12`: hours and minutes.
    public static func hoursText(_ interval: TimeInterval) -> String {
        let minutes = max(0, Int(interval)) / 60
        return String(format: "%d:%02d", minutes / 60, minutes % 60)
    }

    public static func wholeDays(_ interval: TimeInterval) -> Int {
        max(0, Int(interval)) / 86400
    }
}

public enum ColourFormat: String, Sendable, CaseIterable {
    case hex, rgb, hsl, swiftUI

    /// What the Colours module copies. `hex` is `#RRGGBB`; anything else comes back unchanged.
    public func text(hex: String, isUppercase: Bool, hasHash: Bool) -> String {
        guard let value = UInt32(hex.dropFirst(), radix: 16), hex.count == 7 else { return hex }
        let red = Int(value >> 16 & 0xFF)
        let green = Int(value >> 8 & 0xFF)
        let blue = Int(value & 0xFF)
        switch self {
        case .hex:
            let digits = hex.dropFirst()
            return (hasHash ? "#" : "") + (isUppercase ? digits.uppercased() : digits.lowercased())
        case .rgb:
            return "rgb(\(red), \(green), \(blue))"
        case .hsl:
            let hsl = HSL(red: red, green: green, blue: blue)
            return "hsl(\(hsl.hue), \(hsl.saturation)%, \(hsl.lightness)%)"
        case .swiftUI:
            func part(_ value: Int) -> String {
                String(format: "%.2f", Double(value) / 255)
            }
            return "Color(red: \(part(red)), green: \(part(green)), blue: \(part(blue)))"
        }
    }
}

/// Hue in degrees, the other two in percent.
private struct HSL {
    let hue: Int
    let saturation: Int
    let lightness: Int

    init(red: Int, green: Int, blue: Int) {
        let parts = [red, green, blue].map { Double($0) / 255 }
        let high = parts.max() ?? 0
        let low = parts.min() ?? 0
        let delta = high - low
        let middle = (high + low) / 2
        lightness = Int((middle * 100).rounded())
        guard delta > 0 else {
            hue = 0
            saturation = 0
            return
        }
        saturation = Int((delta / (1 - abs(2 * middle - 1)) * 100).rounded())
        let sector = if high == parts[0] {
            ((parts[1] - parts[2]) / delta).truncatingRemainder(dividingBy: 6)
        } else if high == parts[1] {
            (parts[2] - parts[0]) / delta + 2
        } else {
            (parts[0] - parts[1]) / delta + 4
        }
        hue = Int(((sector * 60 + 360).truncatingRemainder(dividingBy: 360)).rounded())
    }
}

public enum DateFigure: String, Sendable, CaseIterable {
    case weekdayDayMonth, dayMonth, numeric, custom
}

public enum WeekNumbering: String, Sendable, CaseIterable {
    case iso, system
}

/// The text of the Date module.
public struct DateItemText: Sendable {
    public var figure = DateFigure.weekdayDayMonth
    public var pattern = ""
    public var showsWeek = false
    public var numbering = WeekNumbering.iso
    public var locale = RegionalFormat.locale
    public var timeZone = TimeZone.current

    public init() {}

    public init(options: [String: String]) {
        figure = options.choice(ItemOption.dateFigure, default: .weekdayDayMonth)
        pattern = options[ItemOption.datePattern] ?? ""
        showsWeek = options.flag(ItemOption.showsWeek, default: false)
        numbering = options.choice(ItemOption.weekNumbering, default: .iso)
    }

    public func text(for date: Date) -> String {
        let base = dayText(for: date)
        return showsWeek ? "\(base) · W\(week(of: date))" : base
    }

    public func week(of date: Date) -> Int {
        var calendar = numbering == .iso ? Calendar(identifier: .iso8601) : RegionalFormat.calendar
        calendar.timeZone = timeZone
        return calendar.component(.weekOfYear, from: date)
    }

    private func dayText(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        switch figure {
        case .weekdayDayMonth: formatter.setLocalizedDateFormatFromTemplate("EEE d MMM")
        case .dayMonth: formatter.setLocalizedDateFormatFromTemplate("d MMM")
        case .numeric: formatter.setLocalizedDateFormatFromTemplate("dd MM yyyy")
        case .custom:
            // An empty field while typing must not leave the menu bar item blank.
            if pattern.isEmpty {
                formatter.setLocalizedDateFormatFromTemplate("EEE d MMM")
            } else {
                formatter.dateFormat = pattern
            }
        }
        return formatter.string(from: date)
    }
}

/// The lengths Timers offers. Text, so it can be edited in one field: `1, 5, 10, 25, 60`.
public enum TimerPresets {
    public static let standard = [1, 3, 5, 10, 15, 25, 30, 60]

    /// Whole minutes from a day at most, in the order typed. Nothing usable means the standard list.
    public static func parse(_ text: String?) -> [Int] {
        let parts = (text ?? "").split { !$0.isNumber }.compactMap { Int($0) }
        var seen = Set<Int>()
        let minutes = parts.filter { (1 ... 1440).contains($0) && seen.insert($0).inserted }
        return minutes.isEmpty ? standard : minutes
    }
}

/// A duration typed by hand: `25` is minutes, `1:30` is minutes and seconds, `1:02:03` adds hours.
public enum TimerDuration {
    public static let maximum: TimeInterval = 86400

    /// Seconds, or nil for anything that is not a duration from one second to a day.
    public static func parse(_ text: String) -> TimeInterval? {
        if let seconds = parseUnits(text) {
            return seconds
        }
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ":", omittingEmptySubsequences: false)
        guard (1 ... 3).contains(parts.count),
              parts.allSatisfy({ !$0.isEmpty && $0.count <= 5 && $0.allSatisfy { $0.isASCII && $0.isNumber } })
        else { return nil }
        let numbers = parts.compactMap { Int($0) }
        guard numbers.count == parts.count else { return nil }
        let seconds: Int
        switch numbers.count {
        case 1:
            seconds = numbers[0] * 60
        case 2:
            guard numbers[1] < 60 else { return nil }
            seconds = numbers[0] * 60 + numbers[1]
        default:
            guard numbers[1] < 60, numbers[2] < 60 else { return nil }
            seconds = numbers[0] * 3600 + numbers[1] * 60 + numbers[2]
        }
        let value = TimeInterval(seconds)
        return value >= 1 && value <= maximum ? value : nil
    }

    /// "1h 5m", "90s", "2h", "1h5m30s": numbers each followed by h, m or s (in that order, each at most once).
    private static func parseUnits(_ text: String) -> TimeInterval? {
        let units: [(letters: Set<String>, factor: Int)] = [
            (["h", "hr", "hrs", "hour", "hours", "ч", "час", "часа", "часов"], 3600),
            (["m", "min", "mins", "minute", "minutes", "м", "мин", "минут", "минуты"], 60),
            (["s", "sec", "secs", "second", "seconds", "с", "сек", "секунд"], 1),
        ]
        var rest = Substring(text.lowercased().filter { !$0.isWhitespace })
        var total = 0
        var nextUnit = 0
        var found = false
        while !rest.isEmpty {
            let digits = rest.prefix { $0.isASCII && $0.isNumber }
            rest = rest.dropFirst(digits.count)
            let word = rest.prefix { $0.isLetter }
            rest = rest.dropFirst(word.count)
            guard let number = Int(digits), digits.count <= 5,
                  let index = units[nextUnit...].firstIndex(where: { $0.letters.contains(String(word)) })
            else { return nil }
            total += number * units[index].factor
            nextUnit = index + 1
            found = true
        }
        let value = TimeInterval(total)
        return found && value >= 1 && value <= maximum ? value : nil
    }
}

public enum CalendarItemState: Equatable, Sendable {
    case upcoming(AgendaEvent, startsIn: TimeInterval)
    case current(AgendaEvent, endsIn: TimeInterval)
    case callSoon(AgendaEvent)
}

/// The next event worth showing in the Calendar module.
public enum CalendarItem {
    public static func next(
        in events: [AgendaEvent],
        at date: Date,
        windowHours: Int,
        skipsAllDay: Bool,
        includeDeclined: Bool = false
    ) -> AgendaEvent? {
        guard let next = EndsInState(
            events: events,
            at: date,
            includeAllDay: !skipsAllDay,
            includeDeclined: includeDeclined
        ).next else { return nil }
        let limit = date.addingTimeInterval(TimeInterval(windowHours) * 3600)
        return windowHours > 0 && next.start > limit ? nil : next
    }

    /// What the Calendar item says now. A call that starts within five minutes comes first, then an event in
    /// progress, then the next one. Only the upcoming event is limited by the window.
    public static func state(
        in events: [AgendaEvent],
        at date: Date,
        windowHours: Int,
        skipsAllDay: Bool,
        includeDeclined: Bool = false
    ) -> CalendarItemState? {
        let situation = EndsInState(
            events: events,
            at: date,
            includeAllDay: !skipsAllDay,
            includeDeclined: includeDeclined
        )
        if let next = situation.next, next.callURL != nil, next.start.timeIntervalSince(date) <= callLead {
            return .callSoon(next)
        }
        if let current = situation.current.first {
            return .current(current, endsIn: current.end.timeIntervalSince(date))
        }
        if let next = next(
            in: events,
            at: date,
            windowHours: windowHours,
            skipsAllDay: skipsAllDay,
            includeDeclined: includeDeclined
        ) {
            return .upcoming(next, startsIn: next.start.timeIntervalSince(date))
        }
        return nil
    }

    /// How early a call counts as about to begin.
    public static let callLead: TimeInterval = 300

    /// Cut to `limit` characters, the last of them an ellipsis.
    public static func title(_ text: String, limit: Int) -> String {
        text.count > limit ? "\(text.prefix(max(limit - 1, 1)))…" : text
    }
}
