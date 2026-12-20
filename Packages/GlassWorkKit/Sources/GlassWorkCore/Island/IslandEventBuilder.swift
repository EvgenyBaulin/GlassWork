import Foundation

public enum IslandEventBuilder {
    public static let transientDuration: TimeInterval = 4

    /// - Parameter duration: How long an event that passes stays; the user's choice of `transientDuration` scaled.
    public static func events(
        current: IslandInput, previous: IslandInput?, now: Date, duration: TimeInterval = transientDuration,
        meetingLeadMinutes: Int = 5
    ) -> [IslandEvent] {
        var result = ongoing(current, now: now, meetingLeadMinutes: meetingLeadMinutes)
        guard let previous else { return enriched(result, input: current, now: now) }
        result += downloads(current.downloads, previous: previous.downloads, now: now, duration: duration)
        result += network(current, previous: previous, now: now, duration: duration)
        result += developer(current, previous: previous, now: now, duration: duration)
        // Only a result that arrived since the last reading shows, so enabling the island never replays one.
        if case .finished = current.build, current.build != previous.build, let build = current.build {
            result.append(transient(id: "build", kind: .build, detail: .build(build), now: now, duration: duration))
        }
        if previous.battery?.isOnAC == false, let battery = current.battery, battery.isOnAC {
            result.append(transient(
                id: "charging",
                kind: .charging,
                detail: .charging(battery),
                now: now,
                duration: duration
            ))
        }
        if let entry = current.clipboardEntry, entry.id != previous.clipboardEntry?.id {
            result.append(transient(id: "copied", kind: .copied, detail: .copied(entry), now: now, duration: duration))
        }
        if let change = focusChange(current.focus, previous.focus) {
            result.append(transient(id: "focus", kind: .focus, detail: .focus(change), now: now, duration: duration))
        }
        if let rain = current.rain, rain.key != previous.rain?.key {
            result.append(transient(id: "rain", kind: .weather, detail: .weather(rain), now: now, duration: duration))
        }
        if let headphones = headphones(current, previous: previous) {
            result.append(transient(id: "headphones", kind: .airPods, detail: headphones, now: now, duration: duration))
        } else if let changed = levelChange(current.levels, previous.levels), let levels = current.levels {
            result.append(transient(
                id: "levels",
                kind: .volume,
                detail: .levels(levels, changed: changed),
                now: now,
                duration: duration
            ))
        }
        return enriched(result, input: current, now: now)
    }

    /// The moment after files were dropped on the shelf at the notch.
    public static func shelfDrop(count: Int, now: Date, duration: TimeInterval = transientDuration) -> IslandEvent {
        transient(id: "shelfDrop", kind: .shelfDrop, detail: .shelfDrop(count: count), now: now, duration: duration)
    }

    private static func enriched(_ events: [IslandEvent], input: IslandInput, now: Date) -> [IslandEvent] {
        let context = IslandContext(input: input, now: now)
        return events.map { event in
            var event = event
            event.context = context
            return event
        }
    }

    private static func ongoing(_ input: IslandInput, now: Date, meetingLeadMinutes: Int) -> [IslandEvent] {
        var result = calendar(input.calendarEvents, now: now, leadMinutes: meetingLeadMinutes)
        if input.timers.contains(where: { !$0.isPaused && $0.endDate != nil }) {
            result.append(IslandEvent(id: "timers", kind: .timers, since: now, detail: .timers(input.timers)))
        }
        let temperature = input.sensors?.averageCPU
        let isHot = temperature.map { $0 >= Double(input.alerts.highTemperature) } ?? false
        let lowSpace = input.volumes.first { $0.path == "/" && $0.free < input.lowSpaceBytes }
        if isHot || lowSpace != nil {
            let detail = IslandSystemAlert(
                averageCPU: temperature, topProcess: input.processes.max { $0.cpu < $1.cpu },
                lowSpaceVolume: lowSpace
            )
            result.append(IslandEvent(id: "systemAlert", kind: .systemAlert, since: now, detail: .systemAlert(detail)))
        }
        if input.isKeepingAwake, let end = input.keepAwakeEnds, end > now {
            result.append(IslandEvent(id: "keepAwake", kind: .keepAwake, since: now, detail: .keepAwake(endsAt: end)))
        }
        if case let .running(run) = input.build {
            result.append(IslandEvent(id: "build", kind: .build, since: now, detail: .build(.running(run))))
        }
        if let session = input.nowPlaying, session.isPlaying {
            result.append(IslandEvent(id: "nowPlaying", kind: .nowPlaying, since: now, detail: .nowPlaying(session)))
        }
        return result
    }

    private static func calendar(_ events: [AgendaEvent], now: Date, leadMinutes: Int) -> [IslandEvent] {
        let usable = events.filter { !$0.isDeclined && !$0.isAllDay }
        var result: [IslandEvent] = []
        let lead = TimeInterval(min(max(leadMinutes, 1), 60) * 60)
        if let next = usable.filter({ $0.start > now && $0.start <= now.addingTimeInterval(lead) })
            .min(by: { $0.start < $1.start })
        {
            result.append(IslandEvent(id: "meeting:\(next.id)", kind: .meeting, since: now, detail: .meeting(next)))
        }
        // Multi-day timed events become relevant only during their final day.
        if let running = usable.filter({
            $0.start <= now && now < $0.end && $0.end.timeIntervalSince(now) < 86400
        }).min(by: { $0.end < $1.end }) {
            result.append(IslandEvent(
                id: "inProgress:\(running.id)", kind: .inProgress, since: now, detail: .inProgress(running)
            ))
        }
        return result
    }

    private static func network(
        _ current: IslandInput, previous: IslandInput, now: Date, duration: TimeInterval
    ) -> [IslandEvent] {
        var result: [IslandEvent] = []
        if previous.wifi?.link != nil, let wifi = current.wifi, wifi.link == nil {
            result.append(IslandEvent(id: "wifi", kind: .network, since: now, detail: .network(.wifiLost(wifi))))
        }
        if previous.vpn?.isConnected == true, let vpn = current.vpn, !vpn.isConnected {
            result.append(IslandEvent(id: "vpn", kind: .network, since: now, detail: .network(.vpnOff(vpn))))
        }
        if !previous.isTrafficPaused, current.isTrafficPaused {
            let detail = IslandNetworkDetail.trafficPaused(country: current.publicCountry)
            result.append(IslandEvent(id: "netguard", kind: .network, since: now, detail: .network(detail)))
        } else if previous.isTrafficPaused, !current.isTrafficPaused {
            result.append(transient(
                id: "netguard",
                kind: .network,
                detail: .network(.trafficResumed),
                now: now,
                duration: duration
            ))
        }
        if let old = previous.ping, let ping = current.ping, isBadPing(old), !isBadPing(ping) {
            result.append(transient(
                id: "ping",
                kind: .network,
                detail: .network(.pingRecovered(ping)),
                now: now,
                duration: duration
            ))
        }
        return result
    }

    /// Sound moving to headphones, known by name or by a headphone battery of the same name.
    static func headphones(_ current: IslandInput, previous: IslandInput) -> IslandDetail? {
        guard let name = current.levels?.outputName, let old = previous.levels,
              old.outputName != name
        else { return nil }
        let batteries = current.deviceBatteries.filter { $0.kind == .headphones && $0.name.hasPrefix(name) }
        let known = ["airpods", "beats", "headphones", "earbuds", "buds"]
        guard !batteries.isEmpty || known.contains(where: name.lowercased().contains) else { return nil }
        return .headphones(name: name, batteries: batteries)
    }

    /// A mode switched on or off, or another one taking over. The first reading, or one that stops coming, shows
    /// nothing; an off event keeps the name and symbol of the mode that ended.
    static func focusChange(_ current: FocusReading?, _ previous: FocusReading?) -> FocusReading? {
        guard let current, let previous else { return nil }
        if current.isOn, !previous.isOn || current.modeID != previous.modeID {
            return current
        }
        if !current.isOn, previous.isOn {
            return FocusReading(isOn: false, modeID: previous.modeID, name: previous.name, symbol: previous.symbol)
        }
        return nil
    }

    /// Only a change counts: the first reading, or one that stops coming, shows nothing.
    static func levelChange(_ current: SystemLevels?, _ previous: SystemLevels?) -> IslandLevel? {
        guard let current, let previous else { return nil }
        if current.volume != previous.volume || current.isMuted != previous.isMuted {
            return current.volume == nil ? nil : .volume
        }
        if current.brightness != previous.brightness, current.brightness != nil {
            return .brightness
        }
        return nil
    }

    /// While anything downloads, the island shows it with the files that finished meanwhile; when the last one
    /// finishes, they show as done for a moment.
    private static func downloads(
        _ files: [DockFile], previous: [DockFile], now: Date, duration: TimeInterval
    ) -> [IslandEvent] {
        let wasDownloading = Set(previous.filter(\.isDownloading).map(\.path))
        let active = files.filter(\.isDownloading)
        let finished = files.filter { !$0.isDownloading && wasDownloading.contains($0.path) }
        if !active.isEmpty {
            return [IslandEvent(id: "downloads", kind: .downloads, since: now, detail: .downloads(active + finished))]
        }
        guard !finished.isEmpty else { return [] }
        return [transient(
            id: "downloads",
            kind: .downloads,
            detail: .downloads(finished),
            now: now,
            duration: duration
        )]
    }

    private static func isBadPing(_ outcome: PingOutcome) -> Bool {
        if case let .reply(milliseconds) = outcome {
            return milliseconds > 300
        }
        return true
    }

    private static func developer(
        _ current: IslandInput, previous: IslandInput, now: Date, duration: TimeInterval
    ) -> [IslandEvent] {
        var result: [IslandEvent] = []
        if case let .containers(containers, _) = current.docker,
           case let .containers(old, _) = previous.docker
        {
            let running = Set(old.filter(\.isRunning).map(\.id))
            for container in containers where !container.isRunning
                && container.status.lowercased().hasPrefix("exited") && running.contains(container.id)
            {
                result.append(IslandEvent(
                    id: "container:\(container.id)", kind: .devServers, since: now,
                    detail: .devServers(.containerExited(container))
                ))
            }
        }
        if case let .servers(servers) = current.devServers, case let .servers(old) = previous.devServers {
            let known = Set(old.map(\.id))
            for server in servers where !known.contains(server.id) {
                result.append(transient(
                    id: "server:\(server.id)", kind: .devServers, detail: .devServers(.serverAppeared(server)),
                    now: now, duration: duration
                ))
            }
        }
        return result
    }

    private static func transient(
        id: String, kind: IslandEventKind, detail: IslandDetail, now: Date, duration: TimeInterval
    ) -> IslandEvent {
        IslandEvent(id: id, kind: kind, since: now, expires: now.addingTimeInterval(duration), detail: detail)
    }
}
