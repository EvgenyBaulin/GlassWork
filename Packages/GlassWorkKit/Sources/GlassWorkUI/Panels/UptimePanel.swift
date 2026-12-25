import GlassWorkCore
import SwiftUI

struct UptimePanel: View {
    let monitor: SystemMonitor

    var body: some View {
        UptimePanelContent(boot: SystemClock.bootTime() ?? .now, history: monitor.sleeps.history, now: .now)
    }
}

/// Uptime with the boot, the last sleep and wake, the sleep count, the time awake and the latest awake sessions.
struct UptimePanelContent: View {
    let boot: Date
    let history: SleepHistory
    let now: Date
    private static let shownSessions = 5

    var body: some View {
        PanelFrame(module: .uptime, subtitle: loc("since boot")) {
            BigFigure(text: Self.long(now.timeIntervalSince(boot)), size: 26, weight: .heavy)
                .padding(.bottom, 1)
            Divider()
            VStack(spacing: 0) {
                row(loc("Booted"), stamp(boot))
                row(loc("Last sleep"), history.lastSleep.map(stamp) ?? "—")
                row(loc("Last wake"), history.lastWake.map(stamp) ?? "—")
                row(loc("Sleeps since boot"), "\(history.sleepCount)", monospaced: true)
                if let awake = history.awakeTime(now: now) {
                    row(loc("Awake time"), CompactDuration.localized(awake))
                }
            }
            let sessions = history.sessions(limit: Self.shownSessions)
            if !sessions.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 0) {
                    Text(loc("Awake sessions"))
                        .font(.system(size: 12, weight: .semibold))
                        .frame(height: 22, alignment: .top)
                    KeyboardNavigationRows(sessions) { session in
                        row(range(session), CompactDuration.localized(session.duration(now: now)))
                    }
                }
            }
        }
    }

    /// "12 days 4 hours", "4 hours 12 minutes" or "12 minutes": the two largest units, written out.
    static func long(_ interval: TimeInterval) -> String {
        let total = max(0, Int(interval))
        let days = total / 86400
        let hours = total % 86400 / 3600
        let minutes = total % 3600 / 60
        // A zero second unit is left out: "3 days", not "3 days 0 hours".
        let parts: [String] = if days > 0 {
            [loc("Uptime \(days) days"), hours > 0 ? loc("Uptime \(hours) hours") : nil].compactMap(\.self)
        } else if hours > 0 {
            [loc("Uptime \(hours) hours"), minutes > 0 ? loc("Uptime \(minutes) minutes") : nil].compactMap(\.self)
        } else {
            [loc("Uptime \(minutes) minutes")]
        }
        return parts.joined(separator: " ")
    }

    /// Rows are 22 pt apart, the label in the secondary colour.
    private func row(_ title: String, _ value: String, monospaced: Bool = false) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text(value).font(.system(size: 12, design: monospaced ? .monospaced : .default))
        }
        .font(.system(size: 12))
        .lineLimit(1)
        .frame(height: 22, alignment: .top)
    }

    /// "Today 1:05 AM", "Yesterday 11:40 PM" or "Sat 21 Oct, 9:12 AM", in the user's clock.
    private func stamp(_ date: Date) -> String {
        let time = date.timeText
        let calendar = Calendar.current
        if calendar.isDate(date, inSameDayAs: now) {
            return loc("Today \(time)")
        }
        let yesterday = calendar.date(byAdding: .day, value: -1, to: now)
        if let yesterday, calendar.isDate(date, inSameDayAs: yesterday) {
            return loc("Yesterday \(time)")
        }
        let day = date.formatted(Date.FormatStyle().weekday(.abbreviated).day().month(.abbreviated).regional)
        return "\(day), \(time)"
    }

    private func range(_ session: AwakeSession) -> String {
        let start = session.start.timeText
        let end = session.end.map(\.timeText) ?? loc("now")
        return "\(start) – \(end)"
    }
}
