import GlassWorkCore
import SwiftUI

/// Menu bar content of the developer modules.
extension ItemContent {
    static func developer(_ module: ModuleID, _ store: DeveloperStore, options: [String: String]) -> ItemContent {
        switch module {
        case .aiUsage: aiUsage(store.aiUsage, options: options)
        case .git: git(store.git, selected: store.options.gitRepository)
        case .devServers: devServers(store.devServers, options: options)
        case .docker: docker(store.docker, options: options)
        case .ping: ping(store.ping, options: options)
        case .vpn: vpn(store.vpn, options: options)
        case .wifi: connection(store, options: options)
        default: ItemContent(figure: "—", template: "—")
        }
    }

    static func git(_ reading: GitReading?, selected: String?) -> ItemContent {
        let template = "feature/ab…cd ±99 ↑9 ↓9 \(GitOperation.rebase.title)"
        guard let repository = reading?.selected(path: selected), let status = repository.status else {
            var item = ItemContent(figure: "—", template: template)
            item.isDimmed = true
            return item
        }
        var item = ItemContent(figure: gitFigure(status), template: template)
        item.glyph = .dots(filled: status.changed + status.conflicted, faint: 0)
        item.symbol = status.conflicted > 0 || status.operation != nil ? "exclamationmark.triangle" : nil
        item.detail = [repository.name, status.operation.map(\.title)].compactMap(\.self).joined(separator: " · ")
        return item
    }

    private static func gitFigure(_ status: GitStatus) -> String {
        var parts = [DeveloperText.middleTruncated(status.head, to: 13)]
        if let operation = status.operation {
            parts.append(operation.title)
        }
        if status.isClean, status.ahead == 0, status.behind == 0, status.operation == nil {
            parts.append("✓")
        }
        if status.changed > 0 {
            parts.append("±\(status.changed)")
        }
        if status.ahead > 0 {
            parts.append("↑\(status.ahead)")
        }
        if status.behind > 0 {
            parts.append("↓\(status.behind)")
        }
        return parts.joined(separator: " ")
    }

    static func devServers(_ reading: DevServerReading?, options: [String: String] = [:]) -> ItemContent {
        guard case let .servers(found) = reading else {
            var item = ItemContent(figure: "—", template: ":65535")
            item.isDimmed = true
            return item
        }
        // Databases stay in the panel either way, they just stop counting.
        let countsServices = options.flag(ItemOption.countsServices, default: true)
        let servers = countsServices ? found : found.filter { $0.kind == .web }
        let figure = servers.count == 1 ? ":\(servers[0].port)" : "\(servers.count)"
        var item = ItemContent(figure: figure, template: ":65535")
        item.glyph = .dots(filled: servers.count, faint: 0)
        item.detail = servers.prefix(5).map { ":\($0.port) \($0.process)" }.joined(separator: " · ")
        return item
    }

    static func docker(_ reading: DockerReading?, options: [String: String] = [:]) -> ItemContent {
        guard case let .containers(containers, _) = reading else {
            var item = ItemContent(figure: "—", template: "99")
            item.isDimmed = true
            item.detail = reading == .notRunning ? loc("Docker is not running") : nil
            return item
        }
        let running = containers.count(where: \.isRunning)
        let countsAll = options.choice(ItemOption.dockerCount, default: DockerCount.running) == .all
        var item = ItemContent(figure: "\(countsAll ? containers.count : running)", template: "99")
        item.glyph = .dots(filled: running, faint: containers.count - running)
        return item
    }

    static func ping(_ log: PingLog, options: [String: String] = [:]) -> ItemContent {
        let limit = Double(options.number(ItemOption.warnMilliseconds, default: 150))
        let isSlow = (log.latest?.milliseconds ?? 0) > limit
        var item = ItemContent(
            figure: pingFigure(log),
            alert: log.isDown || isSlow ? Palette.red : nil,
            template: "999 ms"
        )
        item.values = log.replies
        item.isDimmed = log.isOffline
        if let stats = log.stats {
            let low = DeveloperText.milliseconds(stats.minimum)
            let high = DeveloperText.milliseconds(stats.maximum)
            item.detail = "\(loc("min")) \(low) · \(loc("max")) \(high)"
        }
        return item
    }

    static func vpn(
        _ reading: VPNReading?,
        options: [String: String] = [:],
        netGuard: NetGuardDisplay? = nil
    ) -> ItemContent {
        // Paused traffic or an unprotected filter outranks the VPN state: it is what needs attention.
        switch netGuard {
        case .blocked:
            var item = ItemContent(figure: loc("Paused"), alert: Palette.red, template: "Off")
            item.symbol = "xmark.shield.fill"
            item.glyph = .symbol
            item.detail = loc("Traffic paused")
            return item
        case .unprotected:
            var item = ItemContent(figure: loc("Off"), alert: Palette.orange, template: "Off")
            item.symbol = "exclamationmark.shield"
            item.glyph = .symbol
            item.detail = loc("Traffic is not protected")
            return item
        default:
            break
        }
        let isConnected = reading?.isConnected == true
        let isGreen = options.flag(ItemOption.greenWhenConnected, default: true)
        var item = ItemContent(
            figure: isConnected ? loc("On") : loc("Off"),
            alert: isConnected && isGreen ? Palette.green : nil,
            template: "Off"
        )
        item.isHidden = !isConnected && options.flag(ItemOption.onlyWhenConnected, default: false)
        item.symbol = isConnected ? "shield.fill" : "shield"
        item.glyph = .symbol
        item.isDimmed = reading?.isConnecting == true || reading?.isConfigured != true
        item.detail = reading?.connectedService?.name
        return item
    }

    private static func connection(_ store: DeveloperStore, options: [String: String]) -> ItemContent {
        guard let wired = store.ethernet, wired.isPrimary else {
            return wifi(store.wifi, signal: store.wifiLastMinute.map(\.value), options: options)
        }
        var item = ItemContent(figure: EthernetText.speed(wired.link), template: "999 Gbit/s")
        item.symbol = "arrow.up.arrow.down"
        item.label = loc("Ethernet")
        item.values = store.ethernetProbes.history.map(\.value)
        item.isDimmed = !wired.link.isActive
        item.detail = EthernetText.summary(wired, ping: store.ethernetProbes.latest, loss: store.ethernetProbes.loss)
        return item
    }

    static func wifi(_ reading: WiFiReading?, signal: [Double], options: [String: String] = [:]) -> ItemContent {
        var item = ItemContent(
            figure: reading?.link.map { DeveloperText.decibels($0.rssi) } ?? "—",
            domain: WiFiSignal.domain,
            template: "−100 dBm"
        )
        item.values = signal
        switch reading {
        case let .connected(link):
            let isWeak = link.rssi < options.number(ItemOption.weakSignal, default: -75)
            item.symbolLevel = isWeak ? 1 / 3 : Double(link.bars) / 3
        case .off:
            item.symbol = "wifi.slash"
            item.figure = loc("Off")
        default:
            item.symbolLevel = 0
            item.isDimmed = true
        }
        return item
    }

    private static func pingFigure(_ log: PingLog) -> String {
        if log.isDown {
            return loc("Down")
        }
        return log.latest?.milliseconds.map(DeveloperText.milliseconds) ?? "—"
    }
}

/// Text shared by developer items and panels.
enum DeveloperText {
    static func milliseconds(_ value: Double) -> String {
        loc("\(Int(value.rounded())) ms")
    }

    /// `25 minutes ago` in the app's language, measured from `now` so a panel and its tests agree. The last
    /// minute, and a time ahead of the clock, read `just now`.
    static func relative(
        _ date: Date,
        to now: Date,
        style: RelativeDateTimeFormatter.UnitsStyle = .full
    ) -> String {
        guard now.timeIntervalSince(date) >= 60 else { return loc("just now") }
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = AppLocalization.locale
        formatter.unitsStyle = style
        return formatter.localizedString(for: date, relativeTo: now)
    }

    /// `25 min ago`, `2 h ago`, then `3 days ago` and longer in full words, as the panels write it.
    static func ago(_ date: Date, to now: Date) -> String {
        let seconds = now.timeIntervalSince(date)
        switch seconds {
        case ..<60: return loc("just now")
        case ..<3600: return loc("\(Int(seconds / 60)) min ago")
        case ..<86400: return loc("\(Int(seconds / 3600)) h ago")
        default: return relative(date, to: now)
        }
    }

    /// `feature/ab…cd`: the end of a branch name is usually what tells branches apart.
    static func middleTruncated(_ text: String, to limit: Int) -> String {
        guard text.count > limit else { return text }
        let tail = limit / 3
        return "\(text.prefix(limit - tail - 1))…\(text.suffix(tail))"
    }

    /// With a true minus sign, as in `−58 dBm`.
    static func decibels(_ value: Int) -> String {
        loc("\(value < 0 ? "−" : "")\(abs(value)) dBm")
    }
}

extension GitOperation {
    /// Short enough for the menu bar item and the badge in the panel.
    var title: String {
        switch self {
        case .merge: loc("Merge")
        case .rebase: loc("Rebase")
        }
    }
}
