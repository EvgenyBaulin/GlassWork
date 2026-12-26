import GlassWorkCore
import SwiftUI

/// Menu bar content of the system modules, following each module's options.
extension ItemContent {
    static func percent(_ value: Double?, metric: Metric, style: NumberStyle) -> ItemContent {
        ItemContent(
            figure: value.map { Format.percent($0, style: style) } ?? "—",
            metric: metric,
            domain: 0 ... 1,
            template: style == .compact ? "100%" : "100.0%"
        )
    }

    static func overview(_ monitor: SystemMonitor, options: [String: String]) -> ItemContent {
        var parts: [(mark: Character, value: String)] = []
        if options.flag(ItemOption.showsCPU, default: true) {
            parts.append((MenuBarArrowText.cpuMark, monitor.cpu.map { Format.percent($0.total) } ?? "—"))
        }
        if options.flag(ItemOption.showsMemory, default: true) {
            parts.append((MenuBarArrowText.memoryMark, monitor.memory.map { Format.percent($0.usedShare) } ?? "—"))
        }
        if options[ItemOption.showsGPU] == "true" {
            let load = monitor.gpus.first?.utilization.map { Format.percent($0) } ?? "—"
            parts.append((MenuBarArrowText.graphicsMark, load))
        }
        if options.flag(ItemOption.showsDisk, default: false) {
            parts.append((MenuBarArrowText.diskMark, overviewDisk(monitor.volumes.first, options: options)))
        }
        var item = ItemContent(
            figure: parts.isEmpty ? "—" : parts.map(\.value).joined(separator: " "),
            metric: .cpu,
            domain: 0 ... 1,
            template: parts.isEmpty ? "100%" : parts.map { "\($0.mark)100%" }.joined(separator: " ")
        )
        // In the bar each number carries the glyph of what it measures; two bare percentages say nothing.
        item.markedFigure = parts.isEmpty ? nil : parts.map { "\($0.mark)\($0.value)" }.joined(separator: " ")
        return item
    }

    /// Used or free share of the first disk, as the Overview option says.
    static func overviewDisk(_ volume: DiskVolume?, options: [String: String]) -> String {
        guard let volume else { return "—" }
        let isFree = options.choice(ItemOption.overviewDisk, default: OverviewDisk.used) == .free
        return Format.percent(isFree ? volume.freeShare : 1 - volume.freeShare)
    }

    static func gpu(_ monitor: SystemMonitor, style: NumberStyle, options: [String: String]) -> ItemContent {
        var item = percent(monitor.gpus.first?.utilization, metric: .gpu, style: style)
        item.graphSpan = options.graphSpan
        return item
    }

    static func cpu(_ monitor: SystemMonitor, style: NumberStyle, options: [String: String]) -> ItemContent {
        var item = percent(monitor.cpu?.total, metric: .cpu, style: style)
        item.graphSpan = options.graphSpan
        let limit = Double(options.number(ItemOption.highlightAbove, default: 80)) / 100
        if let total = monitor.cpu?.total, total >= limit {
            item.alert = Palette.orange
        }
        return item
    }

    static func memory(_ sample: MemorySample?, style: NumberStyle, options: [String: String]) -> ItemContent {
        var item = switch options.choice(ItemOption.memoryFigure, default: MemoryFigure.share) {
        case .share:
            percent(sample?.usedShare, metric: .memory, style: style)
        case .shareAndSwap:
            ItemContent(
                figure: sample.map {
                    loc(
                        "\(Format.percent($0.usedShare, style: style)) · swap \(LocalizedFormat.bytes(Double($0.swapUsed), style: style))"
                    )
                } ?? "—",
                metric: .memory,
                domain: 0 ... 1,
                template: loc(
                    "\(style == .compact ? "100%" : "100.0%") · swap \(sizeTemplate(style))"
                )
            )
        case .gigabytes:
            ItemContent(
                figure: sample.map { LocalizedFormat.bytes(Double($0.used), style: style) } ?? "—",
                metric: .memory,
                domain: 0 ... 1,
                template: sizeTemplate(style)
            )
        case .pressure:
            ItemContent(
                figure: sample.map { pressureTitle($0.pressure) } ?? "—",
                metric: .memory,
                domain: 0 ... 1,
                template: loc("Medium")
            )
        }
        if options.flag(ItemOption.colorsByPressure, default: true) {
            switch sample?.pressure {
            case .warning: item.alert = Palette.orange
            case .critical: item.alert = Palette.red
            default: break
            }
        }
        return item
    }

    /// The widest size figure, which reserves the room in the menu bar.
    private static func sizeTemplate(_ style: NumberStyle) -> String {
        LocalizedFormat.localizedUnit(style == .compact ? "999G" : "999.9 GB")
    }

    private static func pressureTitle(_ pressure: MemoryPressure) -> String {
        switch pressure {
        case .normal: loc("Low")
        case .warning: loc("Medium")
        case .critical: loc("High")
        }
    }

    static func disk(
        _ volume: DiskVolume?,
        activity: DiskActivity?,
        style: NumberStyle,
        options: [String: String]
    ) -> ItemContent {
        let free = volume.map { LocalizedFormat.bytes(Double($0.free), style: style) } ?? "—"
        let read = "↓ \(LocalizedFormat.rate(activity?.read ?? 0, style: style))"
        let written = "↑ \(LocalizedFormat.rate(activity?.write ?? 0, style: style))"
        let wide = "↓ \(LocalizedFormat.localizedUnit(style == .compact ? "999M/s" : "999.9 MB/s"))"
        let isLow = (volume?.freeShare ?? 1) < 0.1
        return switch options.choice(ItemOption.diskFigure, default: DiskFigure.free) {
        case .freePercent:
            ItemContent(
                figure: volume.map { Format.percent($0.freeShare, style: style) } ?? "—",
                metric: .diskRead,
                alert: isLow ? Palette.orange : nil,
                template: style == .compact ? "100%" : "100.0%"
            )
        case .free:
            ItemContent(
                figure: free,
                metric: .diskRead,
                alert: isLow ? Palette.orange : nil,
                template: sizeTemplate(style)
            )
        case .activity:
            ItemContent(figure: read, secondLine: written, metric: .diskRead, template: wide)
        case .both:
            ItemContent(
                figure: "\(free) \(read)",
                secondLine: written,
                metric: .diskRead,
                alert: isLow ? Palette.orange : nil,
                template: "\(sizeTemplate(.precise)) \(wide)"
            )
        }
    }

    static func network(
        _ sample: NetworkSample?, style: NumberStyle, options: [String: String],
        ethernet: EthernetReading? = nil, ping: Double? = nil, loss: Double? = nil,
        wifi: WiFiReading? = nil
    ) -> ItemContent {
        let template = "↓ \(LocalizedFormat.localizedUnit(style == .compact ? "999M/s" : "999.9 Mbit/s"))"
        guard let sample, !sample.isOffline else {
            var item = ItemContent(figure: sample == nil ? "—" : loc("Offline"), template: template)
            item.isDimmed = true
            item.glyph = .symbol
            return item
        }
        let isBits = options.choice(ItemOption.rateUnit, default: RateUnit.bytes) == .bits
        let threshold = Double(options.number(ItemOption.hideBelow, default: 0))
        func text(_ value: Double) -> String {
            guard value >= threshold else { return "—" }
            return isBits ? LocalizedFormat.bitRate(value, style: style) : LocalizedFormat.rate(value, style: style)
        }
        let download = "↓ \(text(sample.download))"
        let upload = "↑ \(text(sample.upload))"
        var item = switch options.choice(ItemOption.networkDirection, default: NetworkDirection.both) {
        case .both: ItemContent(figure: download, secondLine: upload, metric: .download, template: template)
        case .download: ItemContent(figure: download, metric: .download, template: template)
        case .upload: ItemContent(figure: upload, metric: .upload, template: template)
        }
        if let ethernet, ethernet.link.isActive {
            let wired = "\(loc("Ethernet")) · \(EthernetText.summary(ethernet, ping: ping, loss: loss))"
            let wireless = wifi?.link.map { "\(loc("Wi-Fi")) · \(DeveloperText.decibels($0.rssi))" }
            item.detail = (ethernet.isPrimary ? [wired, wireless] : [wireless, wired])
                .compactMap(\.self).joined(separator: "\n")
        }
        return item
    }

    static func battery(_ sample: BatterySample?, style: NumberStyle, options: [String: String]) -> ItemContent {
        let limit = Double(options.number(ItemOption.lowPercent, default: 10)) / 100
        let isLow = (sample?.charge ?? 1) <= limit && sample?.isCharging == false
        let display = HardwareDisplayOptions(options: options)
        let showsTime = display.showsTime && options
            .choice(ItemOption.batteryFigure, default: BatteryFigure.charge) == .timeLeft
        let figure = if showsTime {
            sample?.minutesRemaining.map { TimeInterval($0 * 60).hoursAndMinutes } ?? "—"
        } else {
            sample.map { Format.percent($0.charge, style: style) } ?? "—"
        }
        var item = ItemContent(figure: figure, alert: isLow ? Palette.red : nil, template: showsTime ? "88:88" : "100%")
        if let sample {
            item.glyph = .battery(
                level: sample.charge,
                state: display.showsState ? BatteryPowerState(sample) : .discharging
            )
        }
        if options.flag(ItemOption.hidesWhenFull, default: false), let sample, sample.charge >= 1, sample.isOnAC {
            item.isHidden = true
        }
        return item
    }

    static func uptime(since boot: Date, now: Date = Date(), options: [String: String]) -> ItemContent {
        let interval = now.timeIntervalSince(boot)
        return switch options.choice(ItemOption.uptimeFormat, default: UptimeFormat.compact) {
        case .compact: ItemContent(
                figure: CompactDuration.localized(interval),
                // 99 days 23 hours, the widest the slot is sized for.
                template: CompactDuration.localized(8_636_400)
            )
        case .days: ItemContent(
                figure: loc("\(UptimeFormat.wholeDays(interval)) days"),
                template: loc("\(999) days")
            )
        case .hours: ItemContent(figure: UptimeFormat.hoursText(interval), template: "9999:59")
        }
    }

    static func deviceBatteries(_ all: [DeviceBattery], options: [String: String]) -> ItemContent {
        let display = HardwareDisplayOptions(options: options)
        let devices = display.devices(all)
        let lowest = devices.min { $0.charge < $1.charge }
        var item = ItemContent(
            figure: lowest.map { Format.percent($0.charge) } ?? "—",
            alert: devices.contains { $0.charge < display.warning(for: $0) } ? Palette.red : nil,
            template: "100%"
        )
        item.glyph = .progress(ItemProgress.lowestBattery(devices))
        return item
    }

    static func timers(_ remaining: TimeInterval?, options: [String: String]) -> ItemContent {
        guard options.flag(ItemOption.showsSeconds, default: true) else {
            let minutes = remaining.map { Int(($0 / 60).rounded(.up)) }
            return ItemContent(figure: minutes.map { loc("\($0) min") } ?? "—", template: "888 min")
        }
        return ItemContent(figure: remaining?.clockText ?? "—", template: "88:88")
    }

    /// How many volumes can go. Nothing to eject hides the item or dims it; a running eject and a refusal show too.
    static func eject(_ volumes: [DiskVolume], activity: EjectActivity, options: [String: String]) -> ItemContent {
        eject(volumes, ejecting: activity.ejecting, failures: activity.failures, options: options)
    }

    static func eject(
        _ volumes: [DiskVolume],
        ejecting: Set<String>,
        failures: [String: String],
        options: [String: String]
    ) -> ItemContent {
        let isEjecting = volumes.contains { ejecting.contains($0.path) }
        let failed = volumes.filter { failures[$0.path] != nil && !ejecting.contains($0.path) }
        var item = ItemContent(figure: "\(volumes.count)", template: isEjecting ? loc("Ejecting…") : "88")
        if volumes.isEmpty {
            item.figure = "—"
            item.isHidden = options.flag(ItemOption.ejectHidesWhenEmpty, default: true)
            item.isDimmed = true
        } else if isEjecting {
            item.figure = loc("Ejecting…")
            item.symbol = "eject.circle"
        } else if !failed.isEmpty {
            item.alert = Palette.orange
            item.symbol = "exclamationmark.triangle"
            item.detail = failed.compactMap { volume in failures[volume.path].map { "\(volume.name): \($0)" } }
                .joined(separator: " · ")
        }
        return item
    }

    /// The first city's time, or the first two when the option asks for them.
    static func worldClocks(_ cities: [WorldCity], at now: Date, options: [String: String]) -> ItemContent {
        let count = options.flag(ItemOption.showsTwoCities, default: false) ? 2 : 1
        let settings = WorldClockOptions(options: options)
        var ordered = cities
        if let index = ordered.firstIndex(where: { $0.id == settings.primaryCityID }) {
            ordered.insert(ordered.remove(at: index), at: 0)
        }
        let shown = Array(ordered.prefix(count))
        let time: (WorldCity) -> String = { city in
            settings.timeText(at: now, zone: city.localOrZone)
        }
        var item = ItemContent(
            figure: shown.isEmpty ? "—" : shown.map(time).joined(separator: " · "),
            template: Array(repeating: "88:88 PM", count: count).joined(separator: " · ")
        )
        item.detail = shown.map { "\(settings.showsLabels ? settings.label(for: $0) : "") \(time($0))" }
            .joined(separator: " · ")
        return item
    }

    /// The soonest running timer, with how many there are when several do, or every timer up to three when asked.
    /// Paused timers dim the item.
    static func timers(
        _ timers: [CountdownTimer],
        finished: [FinishedTimer] = [],
        at now: Date,
        options: [String: String]
    ) -> ItemContent {
        // A timer that ran out stays as "Done" until it is dismissed in the panel, unless another one still runs.
        if timers.isEmpty, !finished.isEmpty {
            var done = ItemContent(figure: loc("Done"), alert: Palette.orange, template: "888 min")
            done.symbol = "timer"
            done.detail = finished.map(\.title).joined(separator: " · ")
            return done
        }
        let byRemaining: (CountdownTimer, CountdownTimer) -> Bool = { $0.remaining(at: now) < $1.remaining(at: now) }
        let running = timers.filter { !$0.isPaused }.min(by: byRemaining)
        let shown = running ?? timers.min(by: byRemaining)
        var item = Self.timers(shown?.remaining(at: now), options: options)
        if timers.count >= 2, options.flag(ItemOption.showsEveryTimer, default: false) {
            // Up to three, soonest first, so the item stays narrow enough for a menu bar.
            let listed = timers.sorted(by: byRemaining).prefix(3)
            let each = listed.map { Self.timers($0.remaining(at: now), options: options) }
            item.figure = each.map(\.figure).joined(separator: " · ")
            item.template = each.map(\.template).joined(separator: " · ")
        } else if timers.count >= 2 {
            // The soonest time first, then how many more: "4:12 +1" rather than a bare count in front.
            item.figure = "\(item.figure) +\(timers.count - 1)"
            item.template = "\(item.template) +\(timers.count - 1)"
        }
        if let shown, shown.isPaused {
            item.isDimmed = true
            item.symbol = "pause.circle"
        }
        item.glyph = .progress(ItemProgress.timer(shown, at: now))
        item.detail = timers.isEmpty ? nil : loc("\(timers.count) timers")
        return item
    }

    static func calendar(_ events: [AgendaEvent], at now: Date, options: [String: String]) -> ItemContent {
        let windowHours = options.number(ItemOption.calendarWindowHours, default: 4)
        let state = CalendarItem.state(
            in: events,
            at: now,
            windowHours: windowHours,
            skipsAllDay: false, includeDeclined: true
        )
        let limit = options.number(ItemOption.titleLength, default: 20)
        let widest = String(repeating: "n", count: limit)
        // The longest of the three forms, so the item keeps one width as the state changes.
        let template = [
            calendarText(
                .upcoming(AgendaEvent(id: "", title: widest, start: now, end: now), startsIn: 59 * 60),
                limit: limit
            ),
            calendarText(
                .current(AgendaEvent(id: "", title: widest, start: now, end: now), endsIn: 59 * 60),
                limit: limit
            ),
            calendarText(.callSoon(AgendaEvent(id: "", title: widest, start: now, end: now)), limit: limit),
        ].max { $0.count < $1.count } ?? widest
        var item = ItemContent(figure: state.map { calendarText($0, limit: limit) } ?? "—", template: template)
        item.glyph = .progress(ItemProgress.calendar(state, at: now, windowHours: windowHours))
        return item
    }

    static func calendarText(_ state: CalendarItemState, limit: Int) -> String {
        switch state {
        case let .upcoming(event, startsIn):
            loc("in \(span(startsIn)) · \(CalendarItem.title(event.title, limit: limit))")
        case let .current(event, endsIn):
            loc("now · \(CalendarItem.title(event.title, limit: limit)), \(span(endsIn)) left")
        case let .callSoon(event):
            loc("Join · \(CalendarItem.title(event.title, limit: limit))")
        }
    }

    /// `25 min`, or whole hours from an hour on. Minutes round up, so "0 min" never shows.
    static func span(_ seconds: TimeInterval) -> String {
        let minutes = max(Int((seconds / 60).rounded(.up)), 1)
        return minutes < 60 ? loc("\(minutes) min") : loc("\(minutes / 60) h")
    }

    static func endsIn(_ events: [AgendaEvent], at now: Date, options: [String: String]) -> ItemContent {
        let state = EndsInState(
            events: events,
            at: now,
            includeAllDay: true, includeDeclined: true
        )
        guard let remaining = state.current.first?.end.timeIntervalSince(now) else {
            var free = ItemContent(figure: loc("Free"), template: "8:88:88")
            free.isHidden = !options.flag(ItemOption.showsFree, default: true)
            free.glyph = .progress(0)
            return free
        }
        let warnAt = TimeInterval(options.number(ItemOption.warnMinutes, default: 5) * 60)
        let urgency = EndsInUrgency(remaining: remaining, warnAt: warnAt)
        var item = ItemContent(
            figure: remaining.clockText,
            alert: urgency == .lastMinute ? Palette.red : urgency == .soon ? Palette.orange : nil,
            template: "8:88:88"
        )
        item.glyph = .progress(ItemProgress.endsIn(state, at: now))
        return item
    }

    /// Dimmed with no place: without a city there is no honest time to show.
    static func sunMoon(
        _ place: WeatherPlace?,
        zone: TimeZone,
        at now: Date = Date(),
        options: [String: String]
    ) -> ItemContent {
        let template = "↓ 88:88 PM"
        let shows = options.choice(ItemOption.sunShows, default: SunShows.next)
        guard let place,
              let next = Astronomy.nextEvent(shows, after: now, latitude: place.latitude, longitude: place.longitude)
        else {
            var item = ItemContent(figure: "—", template: template)
            item.isDimmed = place == nil
            return item
        }
        var style = Date.FormatStyle(date: .omitted, time: .shortened).regional
        style.timeZone = zone
        let arrow = next.event == .sunrise ? "↑" : "↓"
        var item = ItemContent(figure: "\(arrow) \(next.date.formatted(style))", template: template)
        item.detail = place.name
        item.glyph = .progress(ItemProgress.sunMoon(at: now, latitude: place.latitude, longitude: place.longitude))
        return item
    }

    static func todos(_ store: AgendaStore, at now: Date, options: [String: String]) -> ItemContent {
        let settings = TodoOptions(options: options)
        let items = settings.filtered(store.todos, at: now)
        let count = settings.countMode.count(in: items, now: now)
        let isGranted = store.remindersAccess == .granted
        var item = ItemContent(figure: isGranted ? "\(count)" : "—", template: "888")
        item.glyph = .progress(ItemProgress.todos(items, at: now))
        item.isHidden = isGranted && count == 0 && options.flag(ItemOption.hidesWhenDone, default: true)
        return item
    }
}

extension SystemMonitor {
    /// The place's own time when Weather knows it, so a sunrise in Tokyo reads as it does in Tokyo.
    var sunZone: TimeZone {
        sunPlace.flatMap { weather.report(for: $0)?.zone } ?? .current
    }
}

public extension ModuleID {
    /// Items that can leave the menu bar by themselves, so their width is measured again on every read.
    var canHideItself: Bool {
        [.nowPlaying, .battery, .todos, .vpn, .endsIn, .timers, .eject, .updates].contains(self)
    }
}

private extension TimeInterval {
    /// `3:42`.
    var hoursAndMinutes: String {
        UptimeFormat.hoursText(self)
    }
}
