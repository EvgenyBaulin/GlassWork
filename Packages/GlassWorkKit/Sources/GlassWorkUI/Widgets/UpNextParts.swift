import GlassWorkCore
import SwiftUI

/// The colours of the Up Next widget in both appearances: white or near black text at fixed strengths.
struct UpNextInk {
    let isDark: Bool

    init(scheme: ColorScheme) {
        isDark = scheme == .dark
    }

    private var base: Color {
        isDark ? .white : Color(hex: "#1D1D1F")
    }

    /// Titles and today's figures.
    var strong: Color {
        base
    }

    /// Times and details of what is still to come.
    var normal: Color {
        base.opacity(0x99 / 255)
    }

    /// Titles of what is over.
    var dimmed: Color {
        base.opacity(0x66 / 255)
    }

    /// Times and details of what is over.
    var faint: Color {
        base.opacity(0x3D / 255)
    }

    /// Section headings and footers.
    var caption: Color {
        base.opacity(0x59 / 255)
    }

    var highlight: Color {
        base.opacity((isDark ? 0x14 : 0x0D) / 255)
    }

    var divider: Color {
        base.opacity(0x1A / 255)
    }

    var accent: Color {
        isDark ? Palette.red : Color(hex: "#B91C1C")
    }
}

/// Dates, times and durations for Up Next, in the given calendar and locale.
struct UpNextFormat {
    let now: Date
    let calendar: Calendar
    let locale: Locale

    private func style(_ style: Date.FormatStyle) -> Date.FormatStyle {
        var style = style
        style.locale = locale
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        return style
    }

    func time(_ date: Date) -> String {
        date.formatted(style(Date.FormatStyle(date: .omitted, time: .shortened)))
    }

    /// "4:19 – 4:50 PM": the two times of an event, with the day period once when it is the same.
    func timeRange(_ start: Date, _ end: Date) -> String {
        var interval = Date.IntervalFormatStyle(date: .omitted, time: .shortened)
        interval.locale = locale
        interval.calendar = calendar
        interval.timeZone = calendar.timeZone
        return (start ..< end).formatted(interval)
    }

    func weekday(_ date: Date) -> String {
        date.formatted(style(Date.FormatStyle().weekday(.wide))).uppercased(with: locale)
    }

    func monthAndDay(_ date: Date) -> String {
        date.formatted(style(Date.FormatStyle().month(.wide).day()))
    }

    func shortMonthAndDay(_ date: Date) -> String {
        date.formatted(style(Date.FormatStyle().month(.abbreviated).day()))
    }

    func dayNumber(_ date: Date) -> String {
        date.formatted(style(Date.FormatStyle().day()))
    }

    func duration(_ span: AgendaDuration) -> String {
        var parts: [String] = []
        if span.hours > 0 { parts.append(loc("\(span.hours) hr")) }
        if span.minutes > 0 || span.hours == 0 { parts.append(loc("\(span.minutes) min")) }
        return parts.joined(separator: " ")
    }

    /// "Tomorrow · Tuesday" or "Wednesday · Nov 4", in capitals, for the heading of a day after today.
    func heading(for day: AgendaDay) -> String {
        switch day.offset {
        case 1: "\(loc("Tomorrow").uppercased(with: locale)) · \(weekday(day.start))"
        default: "\(weekday(day.start)) · \(shortMonthAndDay(day.start).uppercased(with: locale))"
        }
    }

    /// The time column of a row.
    func timeLabel(_ entry: AgendaEntry) -> String {
        if entry.isUntimed { return loc("All day") }
        if entry.continuesFromEarlierDay { return loc("Until \(time(entry.event.end))") }
        return time(entry.event.start)
    }

    /// The line under a title: a countdown for the event to look at, else the place or the length.
    func detail(_ entry: AgendaEntry) -> String {
        let event = entry.event
        if entry.isNext, !entry.isInProgress {
            return loc("in \(duration(AgendaDuration(event.start.timeIntervalSince(now))))")
        }
        if entry.isNext {
            return loc("ends in \(duration(AgendaDuration(event.end.timeIntervalSince(now))))")
        }
        if let place = event.location, !place.isEmpty { return place }
        guard !event.isAllDay else { return "" }
        let length = duration(AgendaDuration(event.end.timeIntervalSince(event.start)))
        return event.callURL == nil ? length : "\(length) · \(loc("video call"))"
    }

    /// The line under a title in the medium widget, which has no time column.
    func compactDetail(_ entry: AgendaEntry) -> String {
        guard !entry.isNext else { return detail(entry) }
        let event = entry.event
        let tail = event.callURL != nil ? loc("video") : event.location
        return [time(event.start), tail].compactMap(\.self).filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

extension View {
    /// Put at an exact spot of the widget, the way the design gives it. One line, cut short at `width`.
    func placed(x: CGFloat, y: CGFloat, width: CGFloat? = nil, alignment: Alignment = .leading) -> some View {
        lineLimit(1)
            .frame(width: width, alignment: alignment)
            .offset(x: x, y: y)
    }
}

extension View {
    /// The whole view opens `url` when there is one. A link, because a plain button does nothing inside a
    /// system widget. Without a link the view is returned as it is.
    @ViewBuilder
    func opening(_ url: URL?) -> some View {
        if let url {
            Link(destination: url) { contentShape(Rectangle()) }
        } else {
            self
        }
    }
}

/// One event of a day: time, calendar stripe, title and a line of detail, in a cell 46 high.
struct UpNextRow: View {
    static let height: CGFloat = 46

    let entry: AgendaEntry
    let format: UpNextFormat
    let ink: UpNextInk
    /// From the time column to the right edge of the text.
    let column: CGFloat

    var body: some View {
        let past = entry.isPast
        let titleWidth = column - 82
        ZStack(alignment: .topLeading) {
            if entry.isNext {
                RoundedRectangle(cornerRadius: 10)
                    .fill(ink.highlight)
                    .frame(width: column + 16, height: Self.height)
                    .offset(x: -8)
            }
            Text(format.timeLabel(entry))
                .font(.system(size: 12, weight: .medium))
                .minimumScaleFactor(0.8)
                .foregroundStyle(past ? ink.faint : ink.normal)
                .placed(x: 0, y: 7, width: 66)
            RoundedRectangle(cornerRadius: 1.5)
                .fill(Color(hex: entry.event.calendarColor).opacity(past ? 0x66 / 255 : 1))
                .frame(width: 3, height: 34)
                .offset(x: 70, y: 6)
            Text(entry.event.title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(past ? ink.dimmed : ink.strong)
                .placed(x: 82, y: 5, width: titleWidth)
            Text(format.detail(entry))
                .font(.system(size: 12))
                .foregroundStyle(past ? ink.faint : entry.isNext ? ink.accent : ink.normal)
                .placed(x: 82, y: 24, width: titleWidth)
        }
        .frame(width: column, height: Self.height, alignment: .topLeading)
        .opening(entry.joinURL)
    }
}

/// The heading of a day after today: a rule and its name.
struct UpNextHeading: View {
    static let height: CGFloat = 34

    let text: String
    let ink: UpNextInk
    let width: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            Rectangle().fill(ink.divider).frame(width: width, height: 1).offset(y: 10)
            Text(text)
                .font(.system(size: 11, weight: .semibold))
                .tracking(0.44)
                .foregroundStyle(ink.caption)
                .placed(x: 0, y: 20)
        }
        .frame(width: width, height: Self.height, alignment: .topLeading)
    }
}
