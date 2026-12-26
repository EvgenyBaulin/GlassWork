import GlassWorkCore
import SwiftUI

/// Seven days as bars, today in full color and the rest toned down, with labels below. With `stack` each bar is
/// split by app and a legend names the apps.
struct ScreenWeekChart: View {
    let days: [ScreenWeekStats.Day]
    let tint: Color
    let height: CGFloat
    var reference: Double?
    var stack: ScreenAppStack?
    var hover: Date?
    var hoverApp: String?
    /// False where the chart is too narrow for the apps' names and for `Today`.
    var isRoomy = true

    private var stacked: ScreenAppStack? {
        stack.flatMap { $0.hasData ? $0 : nil }
    }

    var body: some View {
        VStack(spacing: 2) {
            if let stacked {
                InteractiveChart(
                    series: series(of: stacked),
                    height: height,
                    tooltipDate: Date.FormatStyle(date: .abbreviated, time: .omitted).inAppLanguage,
                    style: .stackedBars(unit: .day),
                    emphasized: days.last?.date,
                    showsTotal: true,
                    initialHover: hover,
                    initialHoverSeries: hoverApp
                )
                WidgetAxisLabels(
                    labels: days.dropLast().map { WidgetDuration.weekday($0.date) }
                        + [isRoomy ? loc("Today") : WidgetDuration.weekday(days.last?.date ?? .now)],
                    highlightedLast: true
                )
                if isRoomy {
                    legend(of: stacked)
                }
            } else {
                InteractiveChart(
                    series: [ChartSeries(
                        id: "week",
                        title: loc("Active"),
                        color: tint,
                        points: days.map { History<Double>.Point(date: $0.date, value: $0.seconds) },
                        format: { WidgetDuration.short($0) }
                    )],
                    height: height,
                    tooltipDate: Date.FormatStyle(date: .abbreviated, time: .omitted).inAppLanguage,
                    style: .bars(unit: .day),
                    reference: reference,
                    emphasized: days.last?.date,
                    initialHover: hover
                )
                WidgetAxisLabels(labels: days.map { WidgetDuration.weekday($0.date) })
            }
        }
    }

    private static let colors: [Color] = [Palette.blue, Palette.teal, Palette.pink]

    private func color(_ index: Int, of series: ScreenAppStack.Series) -> Color {
        series.app == nil ? Color.primary.opacity(0.35) : Self.colors[index % Self.colors.count]
    }

    private func name(_ series: ScreenAppStack.Series) -> String {
        series.app ?? loc("Other")
    }

    private func series(of stack: ScreenAppStack) -> [ChartSeries] {
        stack.series.enumerated().map { index, app in
            ChartSeries(
                id: app.id,
                title: name(app),
                color: color(index, of: app),
                points: zip(days, app.seconds).map { History<Double>.Point(date: $0.date, value: $1) },
                format: { WidgetDuration.short($0) }
            )
        }
    }

    private func legend(of stack: ScreenAppStack) -> some View {
        HStack(spacing: 12) {
            ForEach(Array(stack.series.enumerated()), id: \.element.id) { index, app in
                HStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: 2).fill(color(index, of: app)).frame(width: 8, height: 8)
                    Text(name(app)).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
        .padding(.top, 6)
    }
}
