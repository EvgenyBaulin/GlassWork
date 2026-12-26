import GlassWorkCore
import SwiftUI

/// The time with how far the day, week, month, quarter and year have got, as cards of dots.
struct ModularClockWidget: View {
    let size: WidgetSize
    let now: Date
    var options = WorldClockOptions()
    var localZone = TimeZone.current
    @Environment(\.colorScheme) private var scheme

    private var calendar: Calendar {
        var result = RegionalFormat.calendar
        result.timeZone = localZone
        return result
    }

    private var ink: WidgetInk {
        WidgetInk(scheme: scheme)
    }

    private func progress(_ period: PeriodProgress.Period) -> PeriodProgress {
        PeriodProgress(period, at: now, calendar: calendar)
    }

    var body: some View {
        switch size {
        case .small: small
        case .medium: medium
        case .large: large
        case .extraLarge: extraLarge
        }
    }

    // MARK: Shared pieces

    private var weekDay: String {
        guard options.showsDate else { return "" }
        let week = calendar.component(.weekOfYear, from: now)
        let day = calendar.ordinality(of: .day, in: .year, for: now) ?? 1
        return loc("Week \(week) · Day \(day)")
    }

    private func dateText(abbreviated: Bool) -> String {
        guard options.showsDate else { return "" }
        var style = abbreviated
            ? Date.FormatStyle().weekday(.abbreviated).month(.abbreviated).day()
            : Date.FormatStyle().weekday(.wide).month(.wide).day()
        style = style.inAppLanguage
        style.timeZone = localZone
        return now.formatted(style).uppercased()
    }

    /// The time and its AM/PM, on the baseline of the time.
    private func timeLine(_ fontSize: CGFloat, periodSize: CGFloat, x: CGFloat, y: CGFloat) -> some View {
        let parts = now.timeParts(using: options.regional, timeZone: localZone)
        return HStack(alignment: .lastTextBaseline, spacing: 4) {
            Text(parts.time)
                .font(.system(size: fontSize, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(ink.strong)
            if options.seconds == .show {
                Text(String(format: ":%02d", calendar.component(.second, from: now)))
                    .font(.system(size: periodSize, weight: .medium)).monospacedDigit()
            }
            if let period = parts.period {
                Text(period)
                    .font(.system(size: periodSize, weight: .semibold))
                    .foregroundStyle(ink.normal)
            }
        }
        .lineLimit(1)
        .fixedSize()
        .offset(x: x, y: y)
    }

    private func text(_ string: String, size: CGFloat, _ x: CGFloat, _ y: CGFloat) -> some View {
        FrameText(text: string, x: x, y: y, size: size, color: ink.normal)
    }

    /// Where a row card and its dots sit.
    private struct RowFrame {
        let x: CGFloat
        let y: CGFloat
        let width: CGFloat
        let height: CGFloat
        let dotsX: CGFloat
        let dotsY: CGFloat
        let dotsWidth: CGFloat
    }

    /// A card with a title and a percentage on the first line and the dots under them.
    private func row(_ period: PeriodProgress.Period, _ frame: RowFrame) -> some View {
        let item = progress(period)
        return ZStack(alignment: .topLeading) {
            FramePlate(x: frame.x, y: frame.y, width: frame.width, height: frame.height, ink: ink)
            FrameText(text: period.title, x: frame.dotsX, y: frame.y + 8, weight: .medium, color: ink.strong)
            FrameText(
                text: Format.percent(item.share), x: frame.x + frame.width - 70, y: frame.y + 8,
                weight: .semibold, color: period.textTint, width: 60, alignment: .trailing
            )
            FrameDotBar(value: item.share, tint: period.tint, width: frame.dotsWidth, ink: ink)
                .offset(x: frame.dotsX, y: frame.dotsY)
        }
    }

    // MARK: Sizes

    /// The small size keeps its own layout: date, time and the week.
    private var small: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(dateText(abbreviated: true))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Palette.orange.asText)
            Text(options.timeText(at: now, zone: localZone))
                .font(.system(size: 30, weight: .semibold, design: .rounded))
                .minimumScaleFactor(0.5)
            Spacer()
            Text(options.showsDate ? loc("Week \(calendar.component(.weekOfYear, from: now))") : "")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var medium: some View {
        FrameLayout(size: .medium, give: CGSize(width: 8, height: 0)) { shift in
            FrameText(
                text: dateText(abbreviated: true), x: 16, y: 18, size: 11, weight: .semibold,
                color: PeriodProgress.Period.day.textTint, tracking: 0.44
            )
            timeLine(58, periodSize: 14, x: 16, y: 32)
            text(weekDay, size: 12, 16, 138 + shift.high)
            // The three cards are spread over the height: the gaps between them take up the difference.
            ForEach(Array([PeriodProgress.Period.day, .week, .year].enumerated()), id: \.offset) { index, period in
                let y = 16 + CGFloat(index) * (47 + shift.high / 2)
                row(period, RowFrame(
                    x: 186, y: y, width: 162 + shift.wide, height: 42, dotsX: 196, dotsY: y + 26,
                    dotsWidth: 141 + shift.wide
                ))
            }
        }
    }

    private var large: some View {
        FrameLayout(size: .large, give: CGSize(width: 8, height: 24)) { shift in
            FrameText(
                text: dateText(abbreviated: false), x: 16, y: 18, size: 11, weight: .semibold,
                color: PeriodProgress.Period.day.textTint, tracking: 0.44
            )
            timeLine(60, periodSize: 14, x: 16, y: 32)
            // Ends at the edge of the cards: the Russian line is longer than the room after x 240.
            FrameText(
                text: weekDay, x: 196 + shift.wide, y: 62, size: 12, color: ink.normal, width: 152,
                alignment: .trailing
            )
            ForEach(
                Array([PeriodProgress.Period.day, .week, .month, .year].enumerated()),
                id: \.offset
            ) { index, period in
                let y = 116 + CGFloat(index) * (62 + shift.high / 3)
                row(period, RowFrame(
                    x: 16, y: y, width: 332 + shift.wide, height: 54, dotsX: 26, dotsY: y + 38, dotsWidth: 177
                ))
            }
        }
    }

    // MARK: XL

    private var extraLarge: some View {
        FrameLayout(size: .extraLarge, give: CGSize(width: 48, height: 24)) { shift in
            FrameText(
                text: dateText(abbreviated: false), x: 16, y: 18, size: 12, weight: .semibold,
                color: PeriodProgress.Period.day.textTint, tracking: 0.48
            )
            timeLine(96, periodSize: 18, x: 16, y: 34)
            text(loc("\(weekDay) of \(calendar.range(of: .day, in: .year, for: now)?.count ?? 365)"), size: 14, 16, 150)
            yearRing(down: shift.high)
            Rectangle().fill(ink.divider).frame(width: 1, height: 350 + shift.high).offset(x: 380, y: 16)
            card(.day, column: 0, row: 0, shift: shift, left: leftToday)
            card(.week, column: 1, row: 0, shift: shift, left: loc("\(progress(.week).daysLeft) days left"))
            card(.month, column: 0, row: 1, shift: shift, left: loc("\(progress(.month).daysLeft) days left"))
            card(
                .quarter, column: 1, row: 1, shift: shift,
                left: "Q\(quarterNumber) · " + loc("\(progress(.quarter).daysLeft) days left")
            )
            card(.year, column: 0, row: 2, shift: shift, left: loc("\(progress(.year).daysLeft) days left"))
            weekendCard(shift)
        }
    }

    private var quarterNumber: Int {
        (calendar.component(.month, from: now) - 1) / 3 + 1
    }

    private var leftToday: String {
        let minutes = Int(progress(.day).end.timeIntervalSince(now) / 60)
        return loc("\(minutes / 60) h \(minutes % 60) min left")
    }

    private func yearRing(down: CGFloat) -> some View {
        let year = progress(.year)
        let days = calendar.range(of: .day, in: .year, for: now)?.count ?? 365
        let done = calendar.ordinality(of: .day, in: .year, for: now) ?? 1
        return ZStack(alignment: .topLeading) {
            RingGauge(value: year.share, tint: Palette.green, lineWidth: 14) {
                VStack(spacing: 0) {
                    Text(Format.percent(year.share))
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .foregroundStyle(ink.strong)
                    Text(loc("of \(String(calendar.component(.year, from: now)))"))
                        .font(.system(size: 11))
                        .foregroundStyle(ink.normal)
                }
            }
            .frame(width: 140, height: 140)
            .offset(x: 16, y: 204 + down)
            FrameText(
                text: loc("Year \(String(calendar.component(.year, from: now)))"), x: 176, y: 232 + down, size: 15,
                weight: .semibold, color: ink.strong
            )
            text(loc("\(done) days done"), size: 12, 176, 254 + down)
            FrameText(
                text: loc("\(days - done) days to go"), x: 176, y: 272 + down, weight: .medium,
                color: PeriodProgress.Period.year.textTint
            )
        }
    }

    private func card(
        _ period: PeriodProgress.Period,
        column: Int,
        row: Int,
        shift: FrameShift,
        left: String
    ) -> some View {
        let frame = FrameCardSlot(column: column, row: row, shift: shift)
        let (x, y) = (frame.x, frame.y)
        let item = progress(period)
        return ZStack(alignment: .topLeading) {
            FramePlate(x: x, y: y, width: frame.width, height: frame.height, ink: ink)
            FrameText(text: period.title, x: x + 12, y: y + 12, weight: .medium, color: ink.strong)
            FrameText(
                text: Format.percent(item.share), x: x + 12, y: y + 30, size: 26, weight: .bold, design: .rounded,
                color: period.textTint
            )
            FrameDotBar(value: item.share, tint: period.tint, width: 132 + shift.wide / 2, ink: ink)
                .offset(x: x + 12, y: y + 74)
            FrameText(text: left, x: x + 12, y: y + 88, size: 10, color: ink.normal)
        }
    }

    private func weekendCard(_ shift: FrameShift) -> some View {
        let weekend = WeekendCountdown(at: now, calendar: calendar)
        let days = Int(weekend.remaining / 86400)
        let hours = Int(weekend.remaining.truncatingRemainder(dividingBy: 86400) / 3600)
        let frame = FrameCardSlot(column: 1, row: 2, shift: shift)
        let (x, y) = (frame.x, frame.y)
        let title = weekend.isWeekend ? loc("Weekend ends in") : loc("Weekend in")
        let figure = weekend.isWeekend ? CompactDuration.localized(weekend.remaining) : loc("\(days) d \(hours) h")
        let sub = weekend.isWeekend ? loc("Weekend now") : loc("\(days) days \(hours) h")
        return ZStack(alignment: .topLeading) {
            FramePlate(x: x, y: y, width: frame.width, height: frame.height, ink: ink)
            FrameText(text: title, x: x + 12, y: y + 12, weight: .medium, color: ink.strong)
            FrameText(
                text: figure, x: x + 12, y: y + 30, size: 26, weight: .bold, design: .rounded,
                color: Color(hex: "#0F766E")
            )
            FrameDotBar(value: weekend.progress, tint: Palette.teal, width: 42, ink: ink)
                .offset(x: x + 12, y: y + 74)
            FrameText(text: sub, x: x + 12, y: y + 88, size: 10, color: ink.normal)
        }
    }
}

extension PeriodProgress.Period {
    /// The darker shade the designs use for a figure, as against the dots.
    var textTint: Color {
        switch self {
        case .day: Color(hex: "#B45309")
        case .week: Color(hex: "#7E22CE")
        case .month: Color(hex: "#1D4ED8")
        case .quarter: Color(hex: "#0E7490")
        case .year: Color(hex: "#15803D")
        }
    }
}
