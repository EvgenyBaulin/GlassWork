import GlassWorkCore
import SwiftUI

struct NetworkPanel: View {
    let monitor: SystemMonitor

    var body: some View {
        NetworkPanelContent(
            network: monitor.network,
            points: { monitor.points($0, in: $1) },
            localIP: NetworkReader.localAddress(),
            ethernet: monitor.developer.ethernet,
            ethernetPing: monitor.developer.ethernetProbes.latest,
            ethernetLoss: monitor.developer.ethernetProbes.loss,
            wifi: monitor.developer.wifi
        )
    }
}

/// The Network panel for one sample. Without a route it shows an offline banner instead of zero rates.
struct NetworkPanelContent: View {
    let network: NetworkSample?
    let points: (Metric, TieredHistory.Range) -> [History<Double>.Point]
    let localIP: String?
    var ethernet: EthernetReading?
    var ethernetPing: Double?
    var ethernetLoss: Double?
    var wifi: WiFiReading?
    @State private var range = TieredHistory.Range.minute
    @State private var showsPublicIP = false
    @State private var publicIP: String?

    var body: some View {
        PanelFrame(module: .network, subtitle: network?.interfaces.first?.name ?? "") {
            if network?.isOffline == true {
                PanelBanner(
                    symbol: "wifi.slash",
                    title: loc("No network connection"),
                    message: loc("Check Wi-Fi or Ethernet. Rates return when a connection is back.")
                )
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 18) {
                    BigFigure(text: network.map { "↓ \(Format.rate($0.download, style: .precise))" } ?? "—")
                    Text(network.map { "↑ \(Format.rate($0.upload, style: .precise))" } ?? "—")
                        .font(.system(size: 18, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                RangePicker(range: $range)
                InteractiveChart(
                    series: [
                        series("download", loc("Download"), Palette.teal, .download),
                        series("upload", loc("Upload"), Palette.blue, .upload),
                    ],
                    mirrored: true,
                    height: 70
                )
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
                    PanelSection(title: loc("Interfaces"), caption: "↓ · ↑") {
                        ForEach(network.interfaces, id: \.name) { interface in
                            InfoRow(
                                title: interface.name,
                                value: "↓ \(Format.rate(interface.download, style: .precise))  ↑ \(Format.rate(interface.upload, style: .precise))"
                            )
                        }
                    }
                    Divider()
                }
                InfoRow(
                    title: loc("This session"),
                    value: "↓ \(Format.bytes(Double(network.sessionReceived), style: .precise))  ↑ \(Format.bytes(Double(network.sessionSent), style: .precise))"
                )
            }
            InfoRow(title: loc("Local IP"), value: localIP ?? "—")
            Toggle(isOn: $showsPublicIP) {
                HStack {
                    Text(loc("Public IP")).foregroundStyle(.secondary)
                    Spacer()
                    Text(showsPublicIP ? publicIP ?? "…" : "•••.•••.•••.•••").monospacedDigit()
                }
                .font(.system(size: 12))
            }
            .toggleStyle(.switch)
            .controlSize(.mini)
            .help(loc("Contacts an external service"))
            .task(id: showsPublicIP) {
                publicIP = showsPublicIP ? await NetworkReader.publicAddress() : nil
            }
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

    @ViewBuilder
    private var wifiRow: some View {
        if let link = wifi?.link {
            InfoRow(title: loc("Wi-Fi"), value: DeveloperText.decibels(link.rssi))
        }
    }

    private func series(_ id: String, _ title: String, _ color: Color, _ metric: Metric) -> ChartSeries {
        ChartSeries(id: id, title: title, color: color, points: points(metric, range)) {
            Format.rate($0, style: .precise)
        }
    }
}
