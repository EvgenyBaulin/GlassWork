import GlassWorkCore
import SwiftUI

extension AppLoadPeriod {
    var label: String {
        switch self {
        case .minute: loc("1 min")
        case .fiveMinutes: loc("5 min")
        case .thirtyMinutes: loc("30 min")
        case .hour: loc("1 h")
        case .twelveHours: loc("12 h")
        case .day: loc("24 h")
        }
    }
}

struct OverviewLoadCard: View {
    let apps: [AppUsage]
    var coveredSeconds: Double?
    @Binding var period: AppLoadPeriod

    private var rows: [AppUsage] { apps.filter { $0.cpu > 0 } }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack {
                    title
                    Spacer(minLength: 12)
                    picker.frame(width: 330)
                }
                VStack(alignment: .leading, spacing: 8) {
                    title
                    picker
                }
            }
            if let coveredSeconds, coveredSeconds > 0, coveredSeconds < Double(period.rawValue) - 1 {
                Text(Self.coverageNote(coveredSeconds))
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            if rows.isEmpty {
                Text(loc("Reading what apps use…")).font(.system(size: 12)).foregroundStyle(.secondary)
            }
            TopApps(apps: rows, sort: .cpu, limit: rows.count)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 12))
    }

    private var title: some View {
        Text(loc("Using the most")).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize()
    }

    private var picker: some View {
        Picker(loc("Period"), selection: $period) {
            ForEach(AppLoadPeriod.allCases, id: \.self) { period in
                Text(period.label).tag(period)
            }
        }
        .labelsHidden()
        .pickerStyle(.segmented)
        .controlSize(.small)
    }

    static func coverageNote(_ seconds: Double) -> String {
        let minutes = max(1, Int(seconds / 60))
        let hours = minutes / 60
        let rest = minutes % 60
        let duration = hours > 0
            ? loc("%lld h %lld min", english: "\(hours) h \(rest) min")
            : loc("%lld min", english: "\(minutes) min")
        return loc("Over %@ — since GlassWork opened", english: "Over \(duration) — since GlassWork opened")
    }
}
