import GlassWorkCore
import SwiftUI

struct TemperatureWidget: View {
    let size: WidgetSize
    let snapshot: WidgetSnapshot
    var chartHover: Date?

    private var sample: SensorSample? { snapshot.sensors }
    private var choice: SensorChoice {
        snapshot.temperatureSource.flatMap(SensorChoice.init(rawValue:)) ?? .averageCPU
    }

    private var listedSample: SensorSample? {
        guard var sample else { return nil }
        let groups = SensorGroupOptions(options: snapshot.displayOptions(.sensors).values)
        sample.readings = sample.readings.filter { groups.shows($0.group) }
        return sample
    }

    private var hasHistory: Bool {
        snapshot.temperatureHistory?.isEmpty == false
    }

    /// Averages that come after the CPU one, for the medium size.
    private var others: [(title: String, celsius: Double)] {
        guard let sample else { return [] }
        let rows: [(String, Double?)] = [
            (loc("GPU avg"), sample.averageGPU),
            (loc("SoC avg"), sample.averageSoC),
            (loc("SSD"), sample.average(of: [.storage])),
            (loc("Battery"), sample.average(of: [.battery])),
            (loc("Ambient"), sample.average(of: [.ambient])),
        ]
        return rows.compactMap { title, value in value.map { (title, $0) } }
    }

    var body: some View {
        if sample == nil {
            WidgetChecking(symbol: "thermometer.medium", tint: Palette.red)
        } else {
            readings
        }
    }

    @ViewBuilder private var readings: some View {
        switch size {
        case .small: summary(figure: 44)
        case .medium:
            GeometryReader { _ in
                HStack(alignment: .top, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        summary(figure: hasHistory ? 34 : 44)
                        if hasHistory {
                            GeometryReader { geometry in
                                history(height: geometry.size.height)
                            }
                            .frame(maxHeight: 50)
                        } else {
                            Spacer(minLength: 0)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    VStack(spacing: 6) {
                        ForEach(others.prefix(4), id: \.title) { row in
                            InfoRow(title: row.title, value: Format.temperature(row.celsius))
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        case .large:
            GeometryReader { geometry in
                VStack(alignment: .leading, spacing: 6) {
                    summary(figure: 36)
                    if hasHistory {
                        history(height: min(70, geometry.size.height * 0.2))
                    }
                    Divider()
                    list(columns: 2)
                }
            }
        case .extraLarge:
            GeometryReader { geometry in
                HStack(alignment: .top, spacing: 18) {
                    VStack(alignment: .leading, spacing: 6) {
                        summary(figure: 44)
                        if hasHistory {
                            Spacer(minLength: 0)
                            history(height: min(110, geometry.size.height * 0.32))
                        }
                    }
                    .frame(width: geometry.size.width * 0.27, alignment: .leading)
                    Divider()
                    list(columns: 3)
                }
            }
        }
    }

    private func summary(figure: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            WidgetHeader(title: loc("Temperature"), symbol: "thermometer.medium", tint: Palette.red)
            Text(sample?.celsius(for: choice).map(Format.temperature) ?? "—")
                .font(.system(size: figure, weight: .semibold, design: .rounded))
            Text(choice.title).font(.system(size: 12)).foregroundStyle(.secondary)
            if let rpm = sample?.averageFanRPM {
                Label(loc("\(Format.groupedRPM(rpm)) rpm avg"), systemImage: ModuleID.fans.symbol)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Palette.cyan.asText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
    }

    private func history(height: CGFloat) -> some View {
        InteractiveChart(
            series: [ChartSeries(
                id: "temperature",
                title: loc("Temperature"),
                color: Palette.red,
                points: snapshot.temperatureHistory ?? [],
                format: { Format.temperature($0) }
            )],
            height: height,
            initialHover: chartHover
        )
    }

    private func list(columns: Int) -> some View {
        GeometryReader { geometry in
            if let sample = listedSample {
                WidgetSensorList(
                    sample: sample,
                    columns: columns,
                    height: max(0, geometry.size.height - 14),
                    showsKeys: snapshot.displayOptions(.sensors).values.flag(ItemOption.showsSensorKeys, default: true)
                )
            }
        }
    }
}
