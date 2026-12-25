import GlassWorkCore
import SwiftUI

struct VPNPanel: View {
    let reading: VPNReading?
    let since: Date?
    var now = Date()
    /// Network protection, in builds that have it.
    var netGuard: NetGuardController?
    @Environment(\.panelActions) private var actions

    private static let settings = URL(
        string: "x-apple.systempreferences:com.apple.NetworkExtensionSettingsUI.NESettingsUIExtension"
    )

    var body: some View {
        PanelFrame(
            module: .vpn,
            subtitle: subtitle,
            footerTitle: loc("Open VPN Settings…"),
            footerAction: { Self.settings.map(actions.openURL) }
        ) {
            if let reading, reading.isConfigured {
                status(reading)
                if reading.isConnected {
                    Divider()
                    details(reading)
                }
                if !reading.otherServices.isEmpty {
                    Divider()
                    KeyboardNavigationRows(reading.otherServices) { service in
                        serviceRow(service)
                    }
                }
                ReadOnlyNote(text: loc("GlassWork only shows status; it never connects or disconnects."))
            } else if reading == nil {
                PanelMessage(symbol: "shield", title: loc("Loading…"), detail: loc("This takes a few seconds."))
            } else {
                PanelMessage(
                    symbol: "shield",
                    title: loc("No VPN"),
                    detail: loc("No VPN is set up on this Mac.")
                )
            }
            if let netGuard {
                Divider()
                LiveNetworkProtectionRow(controller: netGuard)
            }
        }
    }

    private var subtitle: String {
        guard let reading, !reading.services.isEmpty else { return "" }
        let connected = reading.services.count { $0.status == .connected }
        return loc("\(connected) of \(reading.services.count) connected")
    }

    private func status(_ reading: VPNReading) -> some View {
        HStack(spacing: 10) {
            if reading.isConnected {
                PanelGlyph(kind: .shieldFill, box: 30, color: Palette.green)
            } else {
                PanelGlyph(kind: .shield, box: 30)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(title(reading)).font(.system(size: 16, weight: .semibold))
                if let name = reading.connectedService?.name {
                    Text(name).font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func title(_ reading: VPNReading) -> String {
        if reading.isConnected {
            return loc("Connected")
        }
        return reading.isConnecting ? loc("Connecting…") : loc("Not connected")
    }

    private func details(_ reading: VPNReading) -> some View {
        VStack(alignment: .leading, spacing: ConnectionRow.spacing) {
            if let since {
                ConnectionRow(
                    title: loc("Since"),
                    value: "\(sinceText(since)) · \(ConnectionText.duration(now.timeIntervalSince(since)))"
                )
            }
            if let tunnel = reading.tunnels.first {
                ConnectionRow(title: loc("Interface"), value: tunnel.name, isCode: true)
            }
            if let kind = reading.connectedService?.kind {
                ConnectionRow(title: loc("Type"), value: kind)
            }
            if let tunnel = reading.tunnels.first {
                ConnectionRow(title: loc("Tunnel address"), value: tunnel.address, isCode: true)
            }
        }
    }

    /// "Today 8:21 AM", or the date as well when the tunnel came up on another day.
    private func sinceText(_ date: Date) -> String {
        Calendar.current.isDate(date, inSameDayAs: now) ? loc("Today \(date.timeText)") : date.dateTimeText
    }

    private func serviceRow(_ service: VPNService) -> some View {
        HStack(spacing: 8) {
            PanelGlyph(kind: .shield, box: 16)
            Text("\(service.name) (\(service.kind))")
            Spacer()
            Text(service.status == .connecting ? loc("Connecting…") : loc("Not connected"))
                .foregroundStyle(.tertiary)
        }
        .font(.system(size: 12))
    }
}

struct WiFiPanel: View {
    let reading: WiFiReading?
    let signal: [History<Double>.Point]
    var ethernet: EthernetReading?
    var ethernetPing: Double?
    var ethernetLoss: Double?
    @Environment(\.panelActions) private var actions

    private static let settings = URL(string: "x-apple.systempreferences:com.apple.wifi-settings-extension")

    var body: some View {
        PanelFrame(
            module: .wifi,
            subtitle: subtitle,
            footerTitle: loc("Wi-Fi Settings…"),
            footerAction: { Self.settings.map(actions.openURL) }
        ) {
            if ethernet?.isPrimary == true { ethernetRow }
            switch reading {
            case let .connected(link): connected(link)
            case .notConnected: PanelMessage(symbol: "wifi", title: loc("Not connected"))
            case .off: PanelMessage(symbol: "wifi.slash", title: loc("Wi-Fi is off"))
            case .noHardware: PanelMessage(symbol: "wifi.slash", title: loc("No Wi-Fi on this Mac"))
            case nil: PanelMessage(symbol: "wifi", title: loc("Loading…"), detail: loc("This takes a few seconds."))
            }
            if ethernet?.isPrimary != true { ethernetRow }
        }
    }

    @ViewBuilder
    private var ethernetRow: some View {
        if let ethernet, ethernet.link.isActive {
            InfoRow(
                title: loc("Ethernet"),
                value: EthernetText.summary(ethernet, ping: ethernetPing, loss: ethernetLoss)
            )
        }
    }

    private var subtitle: String {
        reading?.link == nil ? "" : loc("Connected")
    }

    @ViewBuilder
    private func connected(_ link: WiFiLink) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline) {
                Text(DeveloperText.decibels(link.rssi))
                    .font(.system(size: 30, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Spacer()
                quality(link.quality)
            }
            Text(loc("Wi-Fi signal")).font(.system(size: 11)).foregroundStyle(.secondary)
        }
        VStack(spacing: 4) {
            InteractiveChart(
                series: [ChartSeries(
                    id: "signal",
                    title: loc("Signal"),
                    color: Palette.blue,
                    points: signal,
                    format: { DeveloperText.decibels(WiFiSignal.rssi(plotted: $0)) }
                )],
                domain: WiFiSignal.domain,
                height: 48
            )
            HStack {
                Text(loc("60 s ago"))
                Spacer()
                Text(loc("now"))
            }
            .font(.system(size: 10))
            .foregroundStyle(.tertiary)
        }
        Divider()
        VStack(alignment: .leading, spacing: ConnectionRow.spacing) {
            ConnectionRow(title: loc("Band · channel"), value: channel(link))
            if let standard = link.standard {
                ConnectionRow(title: loc("PHY mode"), value: standard)
            }
            ConnectionRow(title: loc("Tx rate"), value: loc("\(Int(link.transmitRate.rounded())) Mb/s"), isCode: true)
            if actions.moduleOptions(.wifi).flag(ItemOption.showsNoise, default: false) {
                ConnectionRow(
                    title: loc("Noise · SNR"),
                    value: "\(DeveloperText.decibels(link.noise)) · \(loc("\(link.signalToNoise) dB"))",
                    isCode: true
                )
            }
        }
        ReadOnlyNote(text: loc("The network name is never read, so no Location permission is needed."))
    }

    private func channel(_ link: WiFiLink) -> String {
        let width = link.width.map { " (\(loc("\($0) MHz")))" } ?? ""
        return "\(link.band.title) · \(link.channel)\(width)"
    }

    private func quality(_ quality: WiFiQuality) -> some View {
        let label: (String, Color) = switch quality {
        case .excellent: (loc("Excellent"), Palette.green)
        case .good: (loc("Good"), Palette.green)
        case .fair: (loc("Fair"), Palette.orange)
        case .weak: (loc("Weak"), Palette.red)
        }
        return Text(label.0).font(.system(size: 13, weight: .semibold)).foregroundStyle(label.1.asText)
    }
}

/// Label on the left, value on the right; addresses and measured figures in the monospaced face, as the design sets
/// them.
private struct ConnectionRow: View {
    /// Rows sit 22 apart in the design.
    static let spacing: CGFloat = 6.5

    let title: String
    let value: String
    var isCode = false

    var body: some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.system(size: 12, design: isCode ? .monospaced : .default))
                .monospacedDigit()
                .lineLimit(1)
        }
        .font(.system(size: 12))
    }
}

enum ConnectionText {
    /// "1 h 24 min", "5 min", "2 d 3 h".
    static func duration(_ interval: TimeInterval) -> String {
        let total = max(0, Int(interval)) / 60
        let days = total / 1440
        let hours = total % 1440 / 60
        let minutes = total % 60
        if days > 0 {
            return loc("\(days) d \(hours) h")
        }
        return hours > 0 ? loc("\(hours) h \(minutes) min") : loc("\(minutes) min")
    }
}
