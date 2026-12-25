import GlassWorkCore
import SwiftUI

/// The wired subject uses the Wi-Fi widget's existing layouts and chart treatment.
struct EthernetSignalWidget: View {
    let context: TimeContext
    let reading: EthernetReading
    var chartHover: Date?

    private var link: EthernetLink { reading.link }
    private var tint: Color { link.isActive ? Palette.teal : Palette.red }
    private var duplex: String { EthernetText.duplex(link) }
    private var ping: String { EthernetText.ping(context.snapshot.ethernetPing, loss: context.snapshot.ethernetLoss) }

    var body: some View {
        switch context.size {
        case .small:
            VStack(alignment: .leading, spacing: 3) {
                header
                figure(size: 30)
                quality
                Spacer(minLength: 0)
                Text(ping)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                chart(seconds: 300, height: 22)
            }
        case .medium:
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    header
                    figure(size: 32)
                    quality
                    Spacer(minLength: 0)
                    secondaryWiFi
                }
                Divider()
                VStack(alignment: .leading, spacing: 4) {
                    WidgetSection(title: loc("Last 5 min"))
                    chart(seconds: 300, height: 76)
                    Text(ping)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        case .large:
            VStack(alignment: .leading, spacing: 8) {
                WidgetTitle(title: loc("Ethernet"), symbol: "arrow.up.arrow.down", tint: Palette.blue)
                summary(size: 30)
                WidgetSection(title: loc("Last 5 minutes"))
                chart(seconds: 300, height: 76)
                Divider()
                facts
                secondaryWiFi
                Spacer(minLength: 0)
            }
        case .extraLarge:
            HStack(alignment: .top, spacing: 18) {
                VStack(alignment: .leading, spacing: 10) {
                    WidgetTitle(title: loc("Ethernet"), symbol: "arrow.up.arrow.down", tint: Palette.blue)
                    summary(size: 40)
                    secondaryWiFi
                    Spacer(minLength: 0)
                }
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    WidgetSection(title: loc("Last 10 minutes"))
                    chart(seconds: 600, height: 110)
                    facts
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private var header: some View {
        HStack {
            WidgetHeader(title: loc("Ethernet"), symbol: "arrow.up.arrow.down", tint: Palette.teal)
            Spacer()
            Image(systemName: "arrow.up.arrow.down")
                .font(.system(size: 14))
                .foregroundStyle(tint)
                .widgetAccentable()
        }
    }

    private var quality: some View {
        Text(duplex)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(tint.asText)
    }

    private func figure(size: CGFloat) -> some View {
        let speed = EthernetText.speedParts(link)
        return HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(speed.value).font(.widgetFigure(size)).monospacedDigit()
            Text(speed.unit).font(.system(size: 11)).foregroundStyle(.secondary)
        }
    }

    private func summary(size: CGFloat) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "arrow.up.arrow.down")
                .font(.system(size: size))
                .foregroundStyle(tint)
                .widgetAccentable()
            VStack(alignment: .leading, spacing: 0) {
                figure(size: size)
                quality
            }
        }
    }

    @ViewBuilder
    private var secondaryWiFi: some View {
        if let wifi = context.snapshot.wifi?.link {
            Text("\(loc("Wi-Fi")) · \(DeveloperText.decibels(wifi.rssi)) · \(wifi.band.title)")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    @ViewBuilder
    private var facts: some View {
        WidgetFact(title: loc("Interface"), value: link.interfaceName)
        WidgetFact(title: loc("Internet response"), value: ping)
    }

    private func chart(seconds: TimeInterval, height: CGFloat) -> some View {
        let since = context.now.addingTimeInterval(-seconds)
        return InteractiveChart(
            series: [ChartSeries(
                id: "ethernet-ping",
                title: loc("Internet response"),
                color: Palette.teal,
                points: (context.snapshot.ethernetHistory ?? []).filter { $0.date >= since },
                format: { loc("\(Int($0.rounded())) ms") }
            )],
            height: height,
            initialHover: chartHover
        )
    }
}
