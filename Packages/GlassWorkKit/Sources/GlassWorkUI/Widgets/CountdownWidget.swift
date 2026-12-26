import GlassWorkCore
import SwiftUI

struct CountdownWidget: View {
    let size: WidgetSize
    let snapshot: WidgetSnapshot
    let now: Date
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let next = snapshot.everyday.sortedDates(from: now).first
        let left = next.map { $0.daysLeft(from: now) }
        if let next, let left, left < 0 {
            passed(next, daysAgo: -left)
        } else {
            VStack(alignment: .leading, spacing: 4) {
                WidgetHeader(title: next?.title ?? loc("Countdown"), symbol: "hourglass", tint: Palette.red)
                Spacer()
                if let left {
                    Text(verbatim: "\(left)")
                        .font(.system(size: 46, weight: .semibold, design: .rounded))
                    Text(loc("days to go")).font(.system(size: 13)).foregroundStyle(.secondary)
                } else {
                    Text(loc("Add a date in settings"))
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// A date that has gone by and does not repeat: a full green ring with a tick and how long ago it was.
    private func passed(_ date: ImportantDate, daysAgo: Int) -> some View {
        let ink = WidgetInk(scheme: scheme)
        // The picture sits in the middle of the widget, whatever size it is given; the title keeps the corner.
        return FrameLayout(size: size, give: CGSize(width: 12, height: 24)) { shift in
            let width = CGFloat(size.width) + shift.wide
            let top = (CGFloat(size.height) + shift.high - 170) / 2
            ModuleIcon(.countdown, size: 18).offset(x: 14, y: 14)
            FrameText(
                text: date.title, x: 38, y: 15, size: 12, weight: .semibold, color: Palette.orange,
                width: width - 52
            )
            Image("CountdownPassedRing", bundle: .module)
                .frame(width: 87, height: 87)
                .offset(x: (width - 87) / 2, y: top + 40.5)
            Image("CountdownPassedCheck", bundle: .module)
                .frame(width: 26, height: 26)
                .offset(x: (width - 26) / 2, y: top + 71)
            FrameText(
                text: loc("Passed \(daysAgo) days ago"), x: 0, y: top + 132, size: 12, weight: .semibold,
                color: ink.strong, width: width, alignment: .center
            )
            FrameText(
                text: date.date.formatted(Date.FormatStyle().weekday(.wide).month(.wide).day().regional),
                x: 0, y: top + 150, size: 11, color: ink.faint, width: width, alignment: .center
            )
        }
    }
}
