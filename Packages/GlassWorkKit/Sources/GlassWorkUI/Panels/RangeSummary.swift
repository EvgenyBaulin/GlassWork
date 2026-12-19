import GlassWorkCore
import SwiftUI

/// Where a panel keeps the range its picker was left on, so the next opening starts there.
enum PanelRange {
    static let cpu = "panelRange.cpu"
    static let gpu = "panelRange.gpu"
    static let sensors = "panelRange.sensors"
}

/// The ends of the chart above ("60 s ago", "now") with the min, average and max of what it shows between them, and
/// a note when the chart starts before the app did.
struct RangeSummary: View {
    let range: TieredHistory.Range
    /// Nil leaves only the ends.
    var stats: RangeStats?
    var reachesBeforeStart = false
    var format: (Double) -> String = { Format.percent($0) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(start).font(.system(size: 10)).foregroundStyle(.tertiary)
                Spacer(minLength: 4)
                if let stats {
                    Text(
                        loc(
                            "min \(format(stats.minimum)) · avg \(format(stats.average)) · max \(format(stats.maximum))"
                        )
                    )
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    Spacer(minLength: 4)
                }
                Text(loc("now")).font(.system(size: 10)).foregroundStyle(.tertiary)
            }
            .lineLimit(1)
            if reachesBeforeStart {
                Label(loc("Since launch"), systemImage: "arrow.left.to.line")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                    .help(loc("Chart reaches back before the app started"))
            }
        }
    }

    private var start: String {
        switch range {
        case .minute: loc("60 s ago")
        case .hour: loc("1 h ago")
        case .day: loc("24 h ago")
        }
    }
}
