import GlassWorkCore
import SwiftUI

/// The big time with seconds, the day's progress and the world clock cities as the widget grows.
struct DigitalClockWidget: View {
    let size: WidgetSize
    let now: Date
    var cities: [WorldCity] = []
    /// False in WidgetKit, where the seconds are a running timer text.
    var showsSeconds = true
    var localZone = TimeZone.current
    var options = WorldClockOptions()
    var primaryLabel: String?

    private func dateText(_ style: Date.FormatStyle) -> String {
        guard options.showsDate else { return "" }
        var style = style.regional
        style.timeZone = localZone
        return now.formatted(style)
    }

    private func caption(_ city: WorldCity) -> String {
        var parts: [String] = []
        if options.showsDate { parts.append(dayWord(city)) }
        if options.showsOffset { parts.append(offsetText(cityOffset(city))) }
        if options.showsWorkingHours {
            let working = options.isWorking(at: now, zone: city.localOrZone)
            parts.append(
                parts.isEmpty
                    ? (working ? loc("Working hours") : loc("Outside working hours"))
                    : (working ? loc("working hours") : loc("outside working hours"))
            )
        }
        return parts.joined(separator: ", ")
    }

    @Environment(\.colorScheme) private var scheme

    private var calendar: Calendar {
        var calendar = RegionalFormat.calendar
        calendar.timeZone = localZone
        return calendar
    }

    private var ink: WidgetInk {
        WidgetInk(scheme: scheme)
    }

    private var dayShare: Double {
        PeriodProgress(.day, at: now, calendar: calendar).share
    }

    private var dateTint: Color {
        PeriodProgress.Period.day.textTint
    }

    var body: some View {
        switch size {
        case .small: small
        case .medium: medium
        case .large: large
        case .extraLarge: extraLarge
        }
    }

    // MARK: Pieces

    private func date(_ pointSize: CGFloat, tracking: CGFloat, y: CGFloat, wide: Bool = true) -> some View {
        let style = wide
            ? Date.FormatStyle().weekday(.wide).month(.wide).day()
            : Date.FormatStyle().weekday(.wide)
        return FrameText(
            text: dateText(style).uppercased(), x: 16, y: y, size: pointSize, weight: .semibold,
            color: dateTint, tracking: tracking
        )
    }

    /// The time, its seconds and AM/PM sharing a baseline. SF Rounded is wider than the design's typeface, so a
    /// clock that would run past `limit` is drawn a little smaller instead.
    private func clock(_ fontSize: CGFloat, x: CGFloat, y: CGFloat, limit: CGFloat) -> some View {
        ViewThatFits(in: .horizontal) {
            ForEach([1.0, 0.94, 0.88, 0.82, 0.76, 0.7], id: \.self) { scale in
                clockLine(fontSize * scale)
            }
        }
        .frame(maxWidth: limit, alignment: .leading)
        .offset(x: x, y: y)
    }

    private func clockLine(_ fontSize: CGFloat) -> some View {
        let parts = now.timeParts(using: options.regional, timeZone: localZone)
        return HStack(alignment: .lastTextBaseline, spacing: 4) {
            Text(parts.time)
                .font(.system(size: fontSize, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(ink.strong)
            if options.seconds != .hide {
                ClockSeconds(now: now, isLive: !showsSeconds, size: fontSize * 0.45, color: ink.faint)
            }
            if let period = parts.period {
                Text(period)
                    .font(.system(size: fontSize * 0.18, weight: .semibold))
                    .foregroundStyle(ink.normal)
            }
        }
        .lineLimit(1)
        .fixedSize()
    }

    private var localCity: String {
        guard options.showsLabels else { return "" }
        if let primaryLabel { return primaryLabel }
        return localZone.identifier.split(separator: "/").last.map { String($0).replacing("_", with: " ") }
            ?? localZone.identifier
    }

    private func offsetText(_ seconds: Int) -> String {
        let minutes = seconds / 60
        let sign = minutes < 0 ? "−" : "+"
        let hours = abs(minutes) / 60
        let rest = abs(minutes) % 60
        return rest == 0 ? "\(sign)\(hours)h" : "\(sign)\(hours)h \(rest)m"
    }

    private var utcText: String {
        guard options.showsOffset else { return "" }
        let minutes = localZone.secondsFromGMT(for: now) / 60
        let sign = minutes < 0 ? "−" : "+"
        let rest = abs(minutes) % 60
        return "UTC\(sign)\(abs(minutes) / 60)" + (rest == 0 ? "" : ":" + String(format: "%02d", rest))
    }

    private func cityOffset(_ city: WorldCity) -> Int {
        city.offset(from: localZone, at: now)
    }

    private func cityTime(_ city: WorldCity) -> (time: String, period: String?) {
        now.timeParts(using: options.regional, timeZone: city.localOrZone)
    }

    /// Today, tomorrow or yesterday where the city is, against the day it is here.
    private func dayWord(_ city: WorldCity) -> String {
        var there = Calendar(identifier: .gregorian)
        there.timeZone = city.localOrZone
        var here = Calendar(identifier: .gregorian)
        here.timeZone = localZone
        let thereDay = there.dateComponents([.year, .month, .day], from: now)
        let hereDay = here.dateComponents([.year, .month, .day], from: now)
        guard let dayThere = Calendar(identifier: .gregorian).date(from: thereDay),
              let dayHere = Calendar(identifier: .gregorian).date(from: hereDay)
        else { return loc("Today") }
        let gap = Calendar(identifier: .gregorian).dateComponents([.day], from: dayHere, to: dayThere).day ?? 0
        return gap > 0 ? loc("Tomorrow") : gap < 0 ? loc("Yesterday") : loc("Today")
    }

    private var leftToday: String {
        let minutes = Int(PeriodProgress(.day, at: now, calendar: calendar).end.timeIntervalSince(now) / 60)
        return loc("\(minutes / 60) h \(minutes % 60) min left today")
    }

    // MARK: Sizes

    /// The small size keeps its own layout: weekday, time and date.
    private var small: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(dateText(.dateTime.weekday(.wide)).uppercased())
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Palette.orange)
            Text(options.timeText(at: now, zone: localZone))
                .font(.system(size: 38, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text(dateText(.dateTime.day().month(.wide)))
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private var medium: some View {
        FrameLayout(size: .medium, give: CGSize(width: 8, height: 0)) { shift in
            date(11, tracking: 0.44, y: 18)
            clock(72, x: 16, y: 34, limit: 332 + shift.wide)
            FrameText(text: "\(localCity) · \(utcText)", x: 16, y: 140 + shift.high, size: 11, color: ink.faint)
            FrameText(
                text: loc("Day \(Format.percent(dayShare))"), x: 268 + shift.wide, y: 140 + shift.high, size: 11,
                weight: .semibold,
                color: dateTint, width: 80, alignment: .trailing
            )
        }
    }

    private var large: some View {
        // The design leaves 38 pt under the cities: a lower widget takes that, a higher one spreads the rows.
        FrameLayout(size: .large, give: CGSize(width: 8, height: 38)) { shift in
            date(11, tracking: 0.44, y: 18)
            clock(80, x: 16, y: 34, limit: 332 + shift.wide)
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 2).fill(ink.track)
                RoundedRectangle(cornerRadius: 2).fill(Palette.orange).frame(width: (332 + shift.wide) * dayShare)
            }
            .frame(width: 332 + shift.wide, height: 6)
            .offset(x: 16, y: 148)
            ForEach(Array(["0", "6", "12", "18", "24"].enumerated()), id: \.offset) { index, label in
                FrameText(
                    text: label, x: 16 + (83 + shift.wide / 4) * CGFloat(index) - 15, y: 160, size: 10,
                    color: ink.faint, width: 30, alignment: .center
                )
            }
            Rectangle().fill(ink.divider).frame(width: 332 + shift.wide, height: 1).offset(x: 16, y: 190)
            ForEach(Array(cities.prefix(3).enumerated()), id: \.element.id) { index, city in
                let y = 204 + CGFloat(index) * (52 + max(shift.high, 0) / 3)
                let time = cityTime(city)
                FrameText(
                    text: options.showsLabels ? options.label(for: city) : "",
                    x: 16,
                    y: y,
                    size: 14,
                    weight: .semibold,
                    color: ink.strong,
                    width: 180
                )
                FrameText(
                    text: caption(city), x: 16, y: y + 19, size: 11,
                    color: ink.faint, width: 180
                )
                FrameText(
                    text: [time.time, time.period].compactMap(\.self).joined(separator: " "),
                    x: 168 + shift.wide, y: y + 2, size: 22, weight: .heavy, design: .rounded, color: ink.strong,
                    width: 180, alignment: .trailing
                )
            }
        }
    }

    private var extraLarge: some View {
        FrameLayout(size: .extraLarge, give: CGSize(width: 48, height: 24)) { shift in
            date(12, tracking: 0.48, y: 20)
            clock(116, x: 16, y: 40, limit: 356)
            FrameText(
                text: weekDay + " · " + localCity, x: 16, y: 200, size: 14, color: ink.normal
            )
            FrameText(
                text: loc("Today").uppercased(), x: 16, y: 262 + shift.high, size: 11, weight: .semibold,
                color: ink.faint, tracking: 0.44
            )
            FrameText(
                text: Format.percent(dayShare), x: 304, y: 261 + shift.high, size: 12, weight: .semibold,
                color: dateTint, width: 60, alignment: .trailing
            )
            FrameDotBar(value: dayShare, tint: Palette.orange, width: 177, ink: ink).offset(x: 16, y: 284 + shift.high)
            FrameText(text: leftToday, x: 16, y: 304 + shift.high, size: 12, color: ink.normal)
            Rectangle().fill(ink.divider).frame(width: 1, height: 350 + shift.high).offset(x: 380, y: 16)
            ForEach(Array(cities.prefix(6).enumerated()), id: \.element.id) { index, city in
                let slot = FrameCardSlot(column: index % 2, row: index / 2, shift: shift)
                let (x, y) = (slot.x, slot.y)
                let time = cityTime(city)
                FramePlate(x: x, y: y, width: slot.width, height: slot.height, ink: ink)
                FrameText(
                    text: options.showsLabels ? options.label(for: city) : "", x: x + 12, y: y + 12, size: 13,
                    weight: .semibold, color: ink.strong,
                    width: slot.width - 24
                )
                FrameText(
                    text: time.time, x: x + 12, y: y + 34, size: 32, weight: .heavy, design: .rounded,
                    color: ink.strong, width: slot.width - 24
                )
                FrameText(
                    text: [
                        time.period,
                        options.showsOffset ? offsetText(cityOffset(city)) : nil,
                        options
                            .showsWorkingHours ?
                            (options
                                .isWorking(at: now, zone: city.localOrZone) ? loc("Working hours") :
                                loc("Outside working hours")) : nil,
                    ].compactMap(\.self).joined(separator: " · "),
                    x: x + 12, y: y + 80, size: 11, color: ink.normal, width: slot.width - 24
                )
            }
        }
    }

    private var weekDay: String {
        guard options.showsDate else { return "" }
        let week = calendar.component(.weekOfYear, from: now)
        let day = calendar.ordinality(of: .day, in: .year, for: now) ?? 1
        return loc("Week \(week) · Day \(day)")
    }
}
