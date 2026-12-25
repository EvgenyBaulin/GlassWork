import Foundation
import GlassWorkCore

/// The help text of a menu bar item: "CPU 23% · min 4% · max 91% since 09:12".
enum ItemTooltip {
    struct Extremes: Equatable {
        var low: Double
        var high: Double
        var since: Date?

        /// Nil while there is nothing to compare.
        init?(_ values: [Double], since: Date?) {
            guard let low = values.min(), let high = values.max() else { return nil }
            self.low = low
            self.high = high
            self.since = since
        }
    }

    static func text(
        title: String,
        figure: String,
        extremes: Extremes?,
        format: (Double) -> String,
        secondLine: String? = nil,
        detail: String? = nil,
        timeStyle: Date.FormatStyle = Date.FormatStyle(date: .omitted, time: .shortened).regional
    ) -> String {
        var text = "\(title) \(figure)"
        if let extremes {
            text += " · \(loc("min")) \(format(extremes.low)) · \(loc("max")) \(format(extremes.high))"
            if let since = extremes.since {
                text += " \(loc("since \(since.formatted(timeStyle))"))"
            }
        }
        if let secondLine {
            text += "\n\(secondLine)"
        }
        if let detail {
            text += "\n\(detail)"
        }
        return text
    }
}

/// What the fans are doing, as the Fans tooltip says it.
public struct FanTooltipContext: Equatable, Sendable {
    public var mode: FanMode
    /// Name of the selected curve preset, shown in Curve mode.
    public var presetName: String

    public init(mode: FanMode, presetName: String) {
        self.mode = mode
        self.presetName = presetName
    }

    var title: String {
        let label = switch mode {
        case .auto: loc("Auto")
        case .curve: loc("By temperature: \(presetName)")
        case .max: loc("Max")
        case .custom: loc("Custom")
        }
        return "\(ModuleID.fans.title) · \(label)"
    }
}

extension ItemTooltip {
    /// "Fans · Curve: Balanced", the speeds, the range over the last hour and the CPU temperature behind them.
    static func fans(
        context: FanTooltipContext?,
        average: Double?,
        eachFan: [Double],
        range: ClosedRange<Double>?,
        averageCPU: Double?
    ) -> String {
        var lines = [context?.title ?? ModuleID.fans.title]
        var speeds = average.map { loc("\(Format.rpm($0)) rpm avg") } ?? "—"
        if eachFan.count >= 2 {
            let names = [loc("L"), loc("R")]
            let perFan = eachFan.prefix(2).enumerated().map { "\(names[$0.offset]) \(Format.rpm($0.element))" }
            speeds += " · " + perFan.joined(separator: " · ")
        }
        lines.append(speeds)
        if let range {
            lines.append(loc("min \(Format.rpm(range.lowerBound)) · max \(Format.rpm(range.upperBound)) (last hour)"))
        }
        if let averageCPU {
            lines.append(loc("Average CPU temperature \(Format.temperature(averageCPU))"))
        }
        return lines.joined(separator: "\n")
    }
}
