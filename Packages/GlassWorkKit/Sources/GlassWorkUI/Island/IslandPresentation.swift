import AppKit
import GlassWorkCore
import SwiftUI

/// Text and accents shared by both sizes of the same event.
@MainActor
struct IslandPresentation {
    let event: IslandEvent
    let now: Date
    var locale = RegionalFormat.locale
    var timeZone = TimeZone.current

    /// Figures are monospaced so they do not jump. Words, such as "no network", are not: a monospaced space
    /// pulls them far apart.
    func design(ofValue value: String) -> Font.Design {
        // "Join" and "in 4 min" are words about a meeting, not a running figure: in code type they looked like errors.
        switch event.detail {
        case .meeting, .inProgress: return .default
        default: break
        }
        return value.contains(" ") && !value.contains(where: \.isNumber) ? .default : .monospaced
    }

    var tint: Color {
        switch event.detail {
        // A meeting to join is good news, not a fault.
        case .meeting: Palette.green
        case .devServers: Palette.red
        case .inProgress: Palette.blue
        case .timers: Palette.orange
        case .systemAlert: event.context.isOverheated ? Palette.orange : Palette.red
        case .network(.pingRecovered): Palette.green
        case .network: Palette.red
        case let .build(reading): buildTint(reading)
        case .charging, .keepAwake: Palette.green
        case .nowPlaying: artworkTint
        case .copied: Palette.teal
        case .shelfDrop: Palette.purple
        case .weather, .downloads: Palette.blue
        case .levels(_, .volume): Palette.pink
        case .levels(_, .brightness): Palette.yellow
        case .headphones: Palette.green
        case .focus: Palette.purple
        }
    }

    private var artworkTint: Color {
        guard let data = event.context.artwork,
              let color = ArtworkCache.shared.prepared(data, id: artworkID)?.tint else { return Palette.pink }
        return Color(nsColor: color)
    }

    var artworkID: String? {
        guard case let .nowPlaying(session) = event.detail else { return nil }
        return session.artworkID ?? "\(session.bundleID ?? ""):\(session.track.title):\(session.track.artist ?? "")"
    }

    var symbol: String {
        switch event.detail {
        case .meeting, .inProgress: "calendar"
        case .timers: "timer"
        case .systemAlert, .devServers(.containerExited): "exclamationmark.triangle"
        case .network: "globe"
        case .build: "hammer.fill"
        case .devServers(.serverAppeared): "play.fill"
        case .charging: "bolt.fill"
        case .keepAwake: "cup.and.heat.waves.fill"
        case .nowPlaying: "music.note"
        case .copied: "doc.on.clipboard"
        case .shelfDrop: "tray"
        case .weather: "cloud.rain"
        case let .levels(levels, .volume): levels.isSilent ? "speaker.slash.fill" : "speaker.wave.2.fill"
        case .levels(_, .brightness): "sun.max.fill"
        case .downloads: "arrow.down"
        case .headphones: "airpodspro"
        case let .focus(reading): focusSymbol(reading)
        }
    }

    var compactLabel: String {
        switch event.detail {
        case .meeting: value
        case let .inProgress(meeting): timeLeft(meeting.end.timeIntervalSince(now))
        case let .timers(timers): soonest(timers)?.title ?? loc("Timers")
        case .systemAlert:
            if event.context.isOverheated {
                loc("Hot")
            } else {
                loc("Disk")
            }
        case .network(.wifiLost): loc("Wi-Fi")
        case .network(.vpnOff): loc("VPN")
        case .network(.pingRecovered): loc("Internet")
        case .network(.trafficPaused): loc("Paused")
        case .network(.trafficResumed): loc("Resumed")
        case let .build(reading): buildName(reading) ?? loc("Build")
        case let .devServers(.containerExited(container)): container.name
        case let .devServers(.serverAppeared(server)): server.tool ?? server.process
        case .charging, .keepAwake, .nowPlaying: ""
        case .copied: loc("Copied")
        case .shelfDrop: loc("Shelf")
        case .weather: loc("Rain")
        case .levels, .headphones: ""
        case let .focus(reading): reading.name ?? loc("Focus")
        case .downloads: ""
        }
    }

    var title: String {
        switch event.detail {
        case let .meeting(meeting), let .inProgress(meeting): meeting.title
        case let .timers(timers): loc("\(timers.count) timers")
        case .systemAlert:
            if !event.context.isOverheated {
                loc("Disk almost full")
            } else {
                loc("Mac is running hot")
            }
        case .network(.wifiLost): loc("Wi-Fi lost")
        case .network(.vpnOff): loc("VPN disconnected")
        case .network(.pingRecovered): loc("Internet response is back to normal")
        case .network(.trafficPaused): loc("Traffic paused")
        case .network(.trafficResumed): loc("Traffic resumed")
        case let .build(reading): buildTitle(reading)
        case let .devServers(.containerExited(container)): containerTitle(container)
        case let .devServers(.serverAppeared(server)): loc("\(server.tool ?? server.process) server is up")
        case .charging:
            if HardwareDisplayOptions(options: event.context.hardwareOptions[ModuleID.battery.rawValue] ?? [:])
                .showsState
            {
                loc("Charging")
            } else {
                loc("Battery")
            }
        case .keepAwake: loc("Keep Awake")
        case let .nowPlaying(session): session.track.title
        case .copied: loc("Copied")
        case .shelfDrop: loc("Added to the Shelf")
        case let .weather(rain): rainTitle(rain)
        case .levels(_, .volume): loc("Volume")
        case .levels(_, .brightness): loc("Brightness")
        case let .downloads(files): downloadsTitle(files)
        case let .headphones(name, _): name
        case let .focus(reading): focusTitle(reading)
        }
    }

    var value: String {
        switch event.detail {
        case let .meeting(meeting): loc("in \(minutes(meeting.start.timeIntervalSince(now)))")
        case let .inProgress(meeting): PlaybackTime.text(meeting.end.timeIntervalSince(now))
        case let .timers(timers): soonest(timers).map(timerValue) ?? ""
        case let .systemAlert(alert):
            if event.context.isOverheated {
                alert.averageCPU.map { Format.temperature($0) } ?? ""
            } else {
                alert.lowSpaceVolume.map { Format.size(Double($0.free)) } ?? ""
            }
        case .network(.wifiLost): loc("lost")
        case .network(.vpnOff): loc("off")
        case let .network(.pingRecovered(outcome)): pingValue(outcome)
        case let .network(.trafficPaused(country)): country.map(NetGuardText.flag) ?? ""
        case .network(.trafficResumed): ""
        case let .build(reading): buildValue(reading)
        case let .devServers(.containerExited(container)): container.status
        case let .devServers(.serverAppeared(server)): ":\(server.port)"
        case let .charging(battery): Format.percent(battery.charge)
        case let .keepAwake(end): PlaybackTime.text(end.timeIntervalSince(now))
        case let .nowPlaying(session): PlaybackTime.text(session.position(at: now))
        case let .copied(entry): clipboardKind(entry.kind)
        case let .shelfDrop(count): "+\(count)"
        case let .weather(rain): clock(rain.phase.moment)
        case let .levels(levels, .volume): volumeText(levels)
        case let .levels(levels, .brightness): Format.percent(levels.brightness ?? 0)
        case let .downloads(files): downloadsValue(files)
        case let .headphones(_, batteries): headphonesValue(batteries)
        case let .focus(reading): focusValue(reading)
        }
    }

    var compactValue: String {
        switch event.detail {
        case let .meeting(meeting): return meeting.callURL == nil ? value : loc("Join")
        case .inProgress: return compactLabel
        case let .devServers(.containerExited(container)):
            if let code = exitCode(container) {
                return loc("exit \(code)")
            }
            return loc("exited")
        case let .build(.finished(result)): return buildCompactOutcome(result)
        default: return value
        }
    }

    /// The left wing's words: the main text, which is kept whole, and a title shown only where there is room.
    /// A calendar event alone already has its time on the right, so its title stands on the left instead. A
    /// meeting still to come shows no title beside its time.
    func compactLeadingText(isAlone: Bool) -> (text: String, detail: String?) {
        let meeting: AgendaEvent
        let isRunning: Bool
        switch event.detail {
        case let .meeting(next): (meeting, isRunning) = (next, false)
        case let .inProgress(current): (meeting, isRunning) = (current, true)
        default: return (compactLabel, nil)
        }
        let title = Self.short(meeting.title)
        guard !title.isEmpty else { return (compactLabel, nil) }
        if isAlone, compactValue == compactLabel {
            return (title, nil)
        }
        return (compactLabel, isRunning ? title : nil)
    }

    /// The first whole words of a title, with "…" when some are left out.
    static func short(_ title: String, limit: Int = 16) -> String {
        guard title.count > limit else { return title }
        var words = ""
        for word in title.split(separator: " ") {
            let next = words.isEmpty ? String(word) : "\(words) \(word)"
            guard next.count < limit else { break }
            words = next
        }
        return (words.isEmpty ? String(title.prefix(limit - 1)) : words) + "…"
    }

    /// Minutes until the end, counted up so that the last one never reads as zero.
    private func timeLeft(_ seconds: TimeInterval) -> String {
        let total = max(Int((seconds / 60).rounded(.up)), 1)
        let duration = if total < 60 {
            loc("\(total) min")
        } else if total % 60 == 0 {
            loc("\(total / 60) h")
        } else {
            loc("\(total / 60) h \(total % 60) min")
        }
        return loc("island.left \(duration)")
    }

    var subtitle: String {
        switch event.detail {
        case let .meeting(meeting), let .inProgress(meeting):
            [meeting.location, "\(clock(meeting.start))–\(clock(meeting.end))"].compactMap(\.self)
                .joined(separator: " · ")
        case let .timers(timers):
            if let end = soonest(timers)?.endDate {
                loc("next ends at \(clock(end))")
            } else {
                ""
            }
        case let .systemAlert(alert):
            [
                // The title already says the Mac is hot; naming the processor again wraps the line in Russian.
                alert.averageCPU.map { Format.temperature($0) },
                event.context.fanRPM.map { loc("fans \(Format.groupedRPM($0)) rpm") },
            ]
            .compactMap(\.self).joined(separator: " · ")
        case .network(.wifiLost): loc("Reconnecting…")
        case let .network(.vpnOff(vpn)): vpn.services.first?.name ?? ""
        case let .network(.pingRecovered(outcome)): pingValue(outcome)
        case let .network(.trafficPaused(country)):
            country.map { loc("IP in \(NetGuardText.countryName($0))") } ?? loc("Country unknown")
        case .network(.trafficResumed): loc("The country is allowed again")
        case let .build(reading): buildSubtitle(reading)
        case let .devServers(.containerExited(container)):
            [container.image, event.context.dockerContext].compactMap(\.self).joined(separator: " · ")
        case let .devServers(.serverAppeared(server)): server.project
        case let .charging(battery):
            [
                HardwareDisplayOptions(options: event.context.hardwareOptions[ModuleID.battery.rawValue] ?? [:])
                    .showsTime ? battery.minutesRemaining
                    .map { loc("full at \(clock(now.addingTimeInterval(Double($0) * 60)))") } : nil,
                battery.adapterWatts.map { loc("\($0) W adapter") },
            ].compactMap(\.self).joined(separator: " · ")
        case let .keepAwake(end):
            [loc("until \(clock(end))"), event.context.keepAwakeIncludesDisplay.map {
                if $0 {
                    loc("Mac + display")
                } else {
                    loc("Mac only")
                }
            }].compactMap(\.self).joined(separator: " · ")
        case let .nowPlaying(session):
            [session.track.artist, event.context.nowPlayingOptions.showsAlbum ? session.track.album : nil]
                .compactMap(\.self).joined(separator: " — ")
        case let .copied(entry):
            [entry.appName.map { loc("from \($0)") }, Format.size(Double(entry.byteCount))]
                .compactMap(\.self).joined(separator: " · ")
        case let .weather(rain): rainSubtitle(rain)
        case let .levels(levels, .volume): levels.outputName ?? ""
        case .levels(_, .brightness): loc("Built-in display")
        case let .downloads(files): files.count == 1 ? files[0].name : ""
        case let .shelfDrop(count): filesText(count)
        case .headphones: loc("Connected")
        case .focus: ""
        }
    }

    /// The mode's own symbol when this system has it, else the moon of Do Not Disturb.
    private func focusSymbol(_ reading: FocusReading) -> String {
        if let symbol = reading.symbol, NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil {
            return symbol
        }
        return "moon.fill"
    }

    private func focusValue(_ reading: FocusReading) -> String {
        if reading.isOn {
            return loc("On")
        }
        return loc("Off")
    }

    private func focusTitle(_ reading: FocusReading) -> String {
        switch (reading.name, reading.isOn) {
        case let (name?, true): loc("\(name) on")
        case let (name?, false): loc("\(name) off")
        case (nil, true): loc("Focus on")
        case (nil, false): loc("Focus off")
        }
    }

    private func buildTint(_ reading: BuildReading) -> Color {
        guard case let .finished(result) = reading else { return Palette.blue }
        return result.succeeded ? Palette.green : Palette.red
    }

    private func buildName(_ reading: BuildReading) -> String? {
        switch reading {
        case let .running(run): run.name
        case let .finished(result): result.name
        }
    }

    private func buildTitle(_ reading: BuildReading) -> String {
        switch reading {
        case let .running(run): run.name.map { loc("Building \($0)") } ?? loc("Building")
        case let .finished(result):
            if result.succeeded {
                loc("Build succeeded")
            } else {
                loc("Build failed")
            }
        }
    }

    /// Time so far while it runs, the outcome once it ended.
    private func buildValue(_ reading: BuildReading) -> String {
        switch reading {
        case let .running(run): PlaybackTime.text(max(now.timeIntervalSince(run.started), 0))
        case let .finished(result): buildOutcome(result)
        }
    }

    /// Short enough for a wing, which sizes itself for proportional text although the value is monospaced.
    private func buildCompactOutcome(_ result: BuildResult) -> String {
        if result.succeeded {
            return loc("island.done")
        }
        return result.errors > 0 ? loc("\(result.errors) err") : loc("failed")
    }

    private func buildOutcome(_ result: BuildResult) -> String {
        if result.succeeded {
            return loc("island.done")
        }
        return result.errors > 0 ? loc("\(result.errors) errors") : loc("failed")
    }

    private func buildSubtitle(_ reading: BuildReading) -> String {
        guard case let .finished(result) = reading else { return "" }
        return [
            result.errors > 0 ? loc("\(result.errors) errors") : nil,
            result.warnings > 0 ? loc("\(result.warnings) warnings") : nil,
            loc("took \(PlaybackTime.text(result.duration))"),
        ].compactMap(\.self).joined(separator: " · ")
    }

    private func filesText(_ count: Int) -> String {
        if count == 1 {
            return loc("1 file")
        }
        return loc("\(count) files")
    }

    private func rainTitle(_ rain: IslandRain) -> String {
        switch rain.phase {
        case let .starts(date): loc("Rain around \(clock(date))")
        case let .stops(date): loc("Rain until \(clock(date))")
        }
    }

    /// The interval of the spell and how hard it falls.
    private func rainSubtitle(_ rain: IslandRain) -> String {
        let intensity: String? = switch rain.intensity {
        case .light: loc("Light rain")
        case .moderate: loc("Moderate rain")
        case .heavy: loc("Heavy rain")
        case nil: nil
        }
        return ["\(clock(rain.start))–\(clock(rain.end))", intensity]
            .compactMap(\.self).joined(separator: " · ")
    }

    /// The buds, not the case, which charges them.
    private func headphonesValue(_ batteries: [DeviceBattery]) -> String {
        let buds = batteries.filter { !$0.name.lowercased().hasSuffix("case") }
        return (buds.isEmpty ? batteries : buds).map(\.charge).min().map { Format.percent($0) } ?? ""
    }

    private func volumeText(_ levels: SystemLevels) -> String {
        if levels.isMuted {
            return loc("Muted")
        }
        return Format.percent(levels.volume ?? 0)
    }

    private func downloadsTitle(_ files: [DockFile]) -> String {
        let active = files.filter(\.isDownloading).count
        if active == 0 {
            return files.count == 1 ? loc("Downloaded") : loc("Downloaded \(files.count) files")
        }
        return active == 1 ? loc("Downloading") : loc("Downloading \(active) files")
    }

    private func downloadsValue(_ files: [DockFile]) -> String {
        guard files.contains(where: \.isDownloading) else { return loc("island.done") }
        return DockFiles.overallProgress(files).map { Format.percent($0) } ?? "…"
    }

    func clock(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, timeZone: timeZone))
    }

    func minutes(_ seconds: TimeInterval) -> String {
        loc("\(Int(max(seconds, 0) / 60)) min")
    }

    func soonest(_ timers: [CountdownTimer]) -> CountdownTimer? {
        let running = timers.filter { !$0.isPaused && !$0.isFinished(at: now) }
        return running.min { $0.remaining(at: now) < $1.remaining(at: now) } ?? timers.first
    }

    func timerValue(_ timer: CountdownTimer) -> String {
        if timer.isFinished(at: now), let end = timer.endDate {
            return "+\(PlaybackTime.text(now.timeIntervalSince(end)))"
        }
        let text = PlaybackTime.text(timer.remaining(at: now))
        return text.count < 5 ? "0\(text)" : text
    }

    func pingValue(_ outcome: PingOutcome) -> String {
        if case let .reply(milliseconds) = outcome {
            return loc("\(Int(milliseconds)) ms")
        }
        return loc("lost")
    }

    private func exitCode(_ container: DockerContainer) -> String? {
        container.status.split(separator: "(").dropFirst().first?.split(separator: ")").first.map(String.init)
    }

    private func containerTitle(_ container: DockerContainer) -> String {
        if let code = exitCode(container) {
            return loc("Container \(container.name) exited (\(code))")
        }
        return loc("Container \(container.name) exited")
    }

    func nextDate(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: locale, timeZone: timeZone))
    }

    private func clipboardKind(_ kind: ClipboardKind) -> String {
        switch kind {
        case .text: loc("Text")
        case .link: loc("Link")
        case .file: loc("File")
        case .color: loc("Colour")
        case .image: loc("PNG")
        }
    }
}
