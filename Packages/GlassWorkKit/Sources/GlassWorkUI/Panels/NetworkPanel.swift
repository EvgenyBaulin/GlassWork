import AppKit
import GlassWorkCore
import SwiftUI

struct NetworkPanel: View {
    let monitor: SystemMonitor
    /// Interface names the way System Settings shows them, read once per opening.
    @State private var titles: [String: String] = [:]

    var body: some View {
        NetworkPanelContent(
            network: monitor.network,
            points: { monitor.displayPoints($0, module: .network, in: $1) },
            localIP: NetworkReader.localAddress(),
            ethernet: monitor.developer.ethernet,
            ethernetPing: monitor.developer.ethernetProbes.latest,
            ethernetLoss: monitor.developer.ethernetProbes.loss,
            wifi: monitor.developer.wifi,
            titles: titles
        )
        .task { titles = NetworkText.titles(NetworkReader.interfaces()) }
    }
}

/// The Network panel for one sample. Without a route it shows an offline banner instead of zero rates.
struct NetworkPanelContent: View {
    let network: NetworkSample?
    let points: (Metric, TieredHistory.Range) -> [History<Double>.Point]
    let localIP: String?
    @Environment(\.panelActions) private var actions
    private var display: HardwareDisplayOptions { HardwareDisplayOptions(options: actions.moduleOptions(.network)) }
    private func rate(_ value: Double) -> String {
        display.values.choice(ItemOption.rateUnit, default: RateUnit.bytes) == .bits
            ? LocalizedFormat.bitRate(value, style: .precise) : LocalizedFormat.rate(value, style: .precise)
    }

    var ethernet: EthernetReading?
    var ethernetPing: Double?
    var ethernetLoss: Double?
    var wifi: WiFiReading?
    /// "Wi-Fi (en0)" by BSD name; an interface without one is shown by its BSD name.
    var titles: [String: String] = [:]
    @State private var range = TieredHistory.Range.minute
    @State private var showsPublicIP = false
    @State private var publicIP: String?

    var body: some View {
        PanelFrame(
            module: .network,
            subtitle: network?.interfaces.first.map { title($0.name) } ?? "",
            footerTitle: localIP == nil ? nil : loc("Copy home network address"),
            footerAction: localIP.map { address in { copy(address) } }
        ) {
            if network?.isOffline == true {
                PanelBanner(
                    symbol: "wifi.slash",
                    title: loc("No network connection"),
                    message: loc("Check Wi-Fi or Ethernet. Rates return when a connection is back.")
                )
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 18) {
                    BigFigure(
                        text: network.map { "↓ \(rate($0.download))" } ?? "—",
                        size: 26,
                        weight: .heavy
                    )
                    Text.arrows(network.map { "↑ \(rate($0.upload))" } ?? "—")
                        .font(.system(size: 18, weight: .heavy, design: .rounded))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                if display.showsHistory {
                    if display.period == nil { RangePicker(range: $range) }
                    VStack(alignment: .leading, spacing: 4) {
                        InteractiveChart(
                            series: [
                                series("upload", loc("Upload"), Palette.teal.opacity(0.9), .upload),
                                series("download", loc("Download"), Palette.teal.opacity(0.45), .download),
                            ],
                            mirrored: true,
                            height: 52,
                            areaOpacity: 1,
                            lineWidth: nil
                        )
                        Text.arrows("\(loc("upload ↑   download ↓"))   \(rangeTitle)")
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            Divider()
            if ethernet?.isPrimary == true {
                ethernetRow
                wifiRow
            } else {
                wifiRow
                ethernetRow
            }
            if let network {
                if !network.isOffline {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(loc("Interfaces")).font(.system(size: 12, weight: .semibold))
                            Spacer()
                            Text.arrows(loc("↓ down · ↑ up")).font(.system(size: 11)).foregroundStyle(.tertiary)
                        }
                        .frame(height: 24, alignment: .top)
                        KeyboardNavigationRows(network.interfaces, id: \.name) { interface in
                            row(title(interface.name), rates(interface)).frame(height: 22, alignment: .top)
                        }
                    }
                    Divider()
                }
                row(
                    loc("This session"),
                    "↓ \(LocalizedFormat.size(Double(network.sessionReceived)))  ↑ \(LocalizedFormat.size(Double(network.sessionSent)))"
                )
            }
            row(loc("Address at home (IP)"), localIP ?? "—")
            VStack(alignment: .leading, spacing: 8) {
                Toggle(isOn: $showsPublicIP) {
                    HStack {
                        Text(loc("Address on the internet (IP)")).foregroundStyle(.secondary)
                        Spacer()
                        Text(showsPublicIP ? publicIP ?? "…" : "•••.•••.•••.•••")
                            .font(.system(size: 12, design: .monospaced))
                    }
                    .font(.system(size: 12))
                }
                .toggleStyle(.switch)
                .controlSize(.mini)
                .help(loc("Contacts an external service"))
                .task(id: showsPublicIP) {
                    publicIP = showsPublicIP ? await NetworkReader.publicAddress() : nil
                }
                Text(Self.publicIPNote)
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private static var publicIPNote: String {
        loc("Hidden until you turn it on. It asks an outside service for the address once.")
    }

    private var rangeTitle: String {
        if let period = display.period { return loc("Last \(Int(period / 60)) min") }
        return switch range {
        case .minute: loc("last minute")
        case .hour: loc("last hour")
        case .day: loc("last 24 hours")
        }
    }

    private func title(_ name: String) -> String {
        titles[name] ?? name
    }

    /// An interface with nothing moving reads "idle" instead of two zero rates.
    private func rates(_ interface: NetworkSample.Interface) -> String {
        guard interface.download > 0 || interface.upload > 0 else { return loc("idle") }
        return "↓ \(rate(interface.download))  ↑ \(rate(interface.upload))"
    }

    /// A label in the secondary colour and a monospaced value.
    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary).lineLimit(1)
            Spacer(minLength: 8)
            Text.arrows(value).font(.system(size: 12, design: .monospaced)).lineLimit(1)
        }
        .font(.system(size: 12))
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

    @ViewBuilder
    private var wifiRow: some View {
        if let link = wifi?.link {
            InfoRow(title: loc("Wi-Fi"), value: DeveloperText.decibels(link.rssi))
        }
    }

    private func series(_ id: String, _ title: String, _ color: Color, _ metric: Metric) -> ChartSeries {
        ChartSeries(id: id, title: title, color: color, points: points(metric, range)) {
            rate($0)
        }
    }

    private func copy(_ address: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(address, forType: .string)
    }
}

enum NetworkText {
    /// "Wi-Fi (en0)" by BSD name, from the names System Settings uses ("Wi-Fi · en0").
    static func titles(_ interfaces: [NetworkInterfaceInfo]) -> [String: String] {
        var titles: [String: String] = [:]
        for info in interfaces where titles[info.name] == nil {
            let suffix = " · \(info.name)"
            titles[info.name] = info.title.hasSuffix(suffix)
                ? "\(info.title.dropLast(suffix.count)) (\(info.name))"
                : info.name
        }
        return titles
    }
}
