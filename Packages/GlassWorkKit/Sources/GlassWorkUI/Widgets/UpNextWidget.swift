import GlassWorkCore
import SwiftUI
import WidgetKit

/// Up Next: today's events, the next one highlighted and the ones that are over dimmed, then the days after.
/// Laid out at the exact spots of the design, in the coordinates of the whole widget.
struct UpNextWidget: View {
    let size: WidgetSize
    let snapshot: WidgetSnapshot
    let now: Date
    var calendar = RegionalFormat.calendar
    var locale = AppLocalization.locale

    @Environment(\.colorScheme) private var scheme

    @Environment(\.widgetContentMargins) private var systemMargins

    /// What WidgetKit leaves around the content, which differs between systems and displays; the design counts
    /// from the widget's own edge. Outside a widget there are no such margins and the host pads by 16.
    private var margins: EdgeInsets {
        systemMargins.leading > 0 || systemMargins.top > 0 ? systemMargins : EdgeInsets(
            top: 16,
            leading: 16,
            bottom: 16,
            trailing: 16
        )
    }

    var body: some View {
        let source = snapshot.outlook ?? snapshot.events
        let projected = snapshot.calendarOptions.map { $0.apply(to: source, at: now) } ?? source
        let sections = AgendaSections(
            events: projected,
            now: now,
            calendar: calendar,
            includeDeclined: snapshot.calendarOptions != nil
        )
        let ink = UpNextInk(scheme: scheme)
        let format = UpNextFormat(now: now, calendar: calendar, locale: locale)
        // The widget may be given less room than the design's size; what is laid out follows the room it has,
        // from the top, so nothing is ever cut off.
        GeometryReader { proxy in
            let margins = margins
            // A widget narrower than the design shrinks as a whole, never grows; the height left is what the
            // rows are counted against.
            let scale = min(1, (proxy.size.width + margins.leading + margins.trailing) / size.width)
            let height = min(size.height, (proxy.size.height + margins.top + margins.bottom) / scale)
            ZStack(alignment: .topLeading) {
                if (snapshot.eventsAccess ?? .granted) != .granted {
                    noAccess(sections: sections, format: format, ink: ink)
                } else {
                    events(sections: sections, format: format, ink: ink, height: height)
                }
            }
            .frame(width: size.width, height: height, alignment: .topLeading)
            .scaleEffect(scale, anchor: .topLeading)
            .offset(x: -margins.leading, y: -margins.top)
        }
    }

    /// Without access to Calendar the design draws the medium widget; the other sizes get a short message.
    @ViewBuilder
    private func noAccess(sections: AgendaSections, format: UpNextFormat, ink: UpNextInk) -> some View {
        if size == .medium {
            UpNextNeedsPermission(sections: sections, format: format, ink: ink)
        } else {
            UpNextNeedsPermissionBrief(ink: ink)
                .frame(width: size.width, height: size.height)
        }
    }

    private func events(
        sections: AgendaSections,
        format: UpNextFormat,
        ink: UpNextInk,
        height: CGFloat
    ) -> some View {
        ZStack(alignment: .topLeading) {
            switch size {
            case .small: UpNextSmall(sections: sections, format: format, ink: ink)
            case .medium:
                if let call = CallStarting.entry(in: sections, now: now) {
                    UpNextCallStarting(entry: call, sections: sections, format: format, ink: ink)
                } else {
                    UpNextMedium(sections: sections, format: format, ink: ink)
                }
            case .large: UpNextLarge(sections: sections, format: format, ink: ink, height: height)
            case .extraLarge: UpNextExtraLarge(sections: sections, format: format, ink: ink, height: height)
            }
        }
    }
}

/// The weekday and the day number, which the small and medium widgets start with.
struct UpNextDayMark: View {
    let sections: AgendaSections
    let format: UpNextFormat
    let ink: UpNextInk

    var body: some View {
        ZStack(alignment: .topLeading) {
            Text(format.weekday(sections.today.start))
                .font(.system(size: 12, weight: .semibold))
                .tracking(0.48)
                .foregroundStyle(ink.accent)
                .placed(x: 16, y: 14)
            Text(format.dayNumber(sections.today.start))
                .font(.system(size: 46, weight: .heavy, design: .rounded))
                .foregroundStyle(ink.strong)
                .placed(x: 14, y: 32)
        }
    }
}

private struct UpNextSmall: View {
    let sections: AgendaSections
    let format: UpNextFormat
    let ink: UpNextInk

    var body: some View {
        let remaining = sections.today.remaining
        ZStack(alignment: .topLeading) {
            UpNextDayMark(sections: sections, format: format, ink: ink)
            if let next = remaining.first {
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(Color(hex: next.event.calendarColor))
                        .frame(width: 3, height: 34)
                        .offset(y: 2)
                    Text(next.event.title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(ink.strong)
                        .placed(x: 10, y: 0, width: 128)
                    Text(format.detail(next))
                        .font(.system(size: 12))
                        .foregroundStyle(next.isNext ? ink.accent : ink.normal)
                        .placed(x: 10, y: 19, width: 128)
                }
                .frame(width: 138, height: 40, alignment: .topLeading)
                .opening(next.joinURL)
                .offset(x: 16, y: 100)
                if remaining.count > 1 {
                    Text(loc("+\(remaining.count - 1) more today"))
                        .font(.system(size: 11))
                        .foregroundStyle(ink.caption)
                        .placed(x: 16, y: 146, width: 138)
                }
            } else {
                Text(sections.today.entries.isEmpty ? loc("No events today") : loc("No more events"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(ink.strong)
                    .placed(x: 16, y: 98, width: 138)
                if let tomorrow = sections.tomorrow.entries.first {
                    Text(loc("Tomorrow: \(tomorrow.event.title)"))
                        .font(.system(size: 12))
                        .foregroundStyle(ink.normal)
                        .placed(x: 16, y: 117, width: 138)
                    Text(format.timeLabel(tomorrow))
                        .font(.system(size: 12))
                        .foregroundStyle(ink.caption)
                        .placed(x: 16, y: 134, width: 138)
                }
            }
        }
    }
}

private struct UpNextMedium: View {
    let sections: AgendaSections
    let format: UpNextFormat
    let ink: UpNextInk

    var body: some View {
        let remaining = sections.today.remaining
        ZStack(alignment: .topLeading) {
            UpNextDayMark(sections: sections, format: format, ink: ink)
            if remaining.isEmpty {
                Text(loc("Nothing left"))
                    .font(.system(size: 11))
                    .foregroundStyle(ink.caption)
                    .placed(x: 16, y: 146, width: 120)
                nothingLeft
            } else {
                Text(loc("\(remaining.count) more today"))
                    .font(.system(size: 11))
                    .foregroundStyle(ink.caption)
                    .placed(x: 16, y: 146, width: 120)
                ForEach(Array(remaining.prefix(3).enumerated()), id: \.offset) { index, entry in
                    row(entry, index: index)
                }
            }
        }
    }

    private func row(_ entry: AgendaEntry, index: Int) -> some View {
        let top = CGFloat(index) * 50
        let width: CGFloat = index == 0 ? 110 : 188
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(Color(hex: entry.event.calendarColor))
                .frame(width: 3, height: 36)
                .offset(y: 2)
            Text(entry.event.title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(ink.strong)
                .placed(x: 10, y: 0, width: width)
            Text(format.compactDetail(entry))
                .font(.system(size: 12))
                .foregroundStyle(entry.isNext ? ink.accent : ink.normal)
                .placed(x: 10, y: 19, width: 188)
            if index == 0 {
                Text(format.timeLabel(entry))
                    .font(.system(size: 12))
                    .foregroundStyle(ink.normal)
                    .placed(x: 126, y: 2, width: 72, alignment: .trailing)
            }
        }
        .frame(width: 198, height: 40, alignment: .topLeading)
        .opening(entry.joinURL)
        .offset(x: 150, y: 16 + top)
    }

    /// Nothing more today: a tick, and the first event of tomorrow below it.
    private var nothingLeft: some View {
        ZStack(alignment: .topLeading) {
            Image("UpNextCheck", bundle: .module)
                .frame(width: 20, height: 20)
                .offset(x: 150, y: 18)
            Text(sections.today.entries.isEmpty ? loc("No events today") : loc("No more events today"))
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(ink.strong)
                .placed(x: 176, y: 19, width: 172)
            Text(loc("Enjoy the evening."))
                .font(.system(size: 12))
                .foregroundStyle(ink.normal)
                .placed(x: 176, y: 38, width: 172)
            if let tomorrow = sections.tomorrow.entries.first {
                Rectangle().fill(ink.divider).frame(width: 198, height: 1).offset(x: 150, y: 68)
                Text(loc("Tomorrow").uppercased(with: format.locale))
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(0.44)
                    .foregroundStyle(ink.caption)
                    .placed(x: 150, y: 80)
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(Color(hex: tomorrow.event.calendarColor))
                    .frame(width: 3, height: 34)
                    .offset(x: 150, y: 100)
                Text(tomorrow.event.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(ink.strong)
                    .placed(x: 160, y: 98, width: 188)
                Text(tomorrowDetail(tomorrow))
                    .font(.system(size: 12))
                    .foregroundStyle(ink.normal)
                    .placed(x: 160, y: 117, width: 188)
            }
        }
    }

    private func tomorrowDetail(_ entry: AgendaEntry) -> String {
        let tail = entry.event.callURL != nil ? loc("video call") : entry.event.location
        return [format.timeLabel(entry), tail].compactMap(\.self).filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// What goes where in a column of days.
private struct UpNextPlacement {
    enum Kind {
        case heading(String)
        case row(AgendaEntry)
        case empty
    }

    let kind: Kind
    let y: CGFloat
}

/// The days one under another, from `y`: today's rows, then a heading and rows for each following day.
private struct UpNextDays: View {
    let days: [AgendaDay]
    let format: UpNextFormat
    let ink: UpNextInk
    let x: CGFloat
    let column: CGFloat
    let emptyText: String
    var showsHeadings = true

    /// Where the first row starts, under the header.
    static let top: CGFloat = 72

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(placed.enumerated()), id: \.offset) { _, item in
                switch item.kind {
                case let .heading(text):
                    UpNextHeading(text: text, ink: ink, width: column)
                        .offset(x: x, y: item.y)
                case let .row(entry):
                    UpNextRow(entry: entry, format: format, ink: ink, column: column)
                        .offset(x: x, y: item.y)
                case .empty:
                    Text(emptyText)
                        .font(.system(size: 13))
                        .foregroundStyle(ink.normal)
                        .placed(x: x, y: item.y + 14, width: column)
                }
            }
        }
    }

    private var placed: [UpNextPlacement] {
        var items: [UpNextPlacement] = []
        var y = Self.top
        for day in days {
            if day.offset > 0, showsHeadings {
                items.append(UpNextPlacement(kind: .heading(format.heading(for: day)), y: y))
                y += UpNextHeading.height
            }
            if day.entries.isEmpty {
                items.append(UpNextPlacement(kind: .empty, y: y))
                y += UpNextRow.height
            }
            for entry in day.entries {
                items.append(UpNextPlacement(kind: .row(entry), y: y))
                y += UpNextRow.height
            }
        }
        return items
    }
}

/// The weekday, the date and something on the right, which every large header has.
private struct UpNextHeader: View {
    let label: String
    let labelColor: Color
    let date: String
    let trailing: String
    let trailingColor: Color
    let ink: UpNextInk
    let x: CGFloat
    /// Where the text on the right ends.
    let right: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            Text(label)
                .font(.system(size: 12, weight: .semibold))
                .tracking(0.48)
                .foregroundStyle(labelColor)
                .placed(x: x, y: 14)
            Text(date)
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(ink.strong)
                .placed(x: x, y: 30, width: right - x - 70)
            Text(trailing)
                .font(.system(size: 15))
                .foregroundStyle(trailingColor)
                .placed(x: right - 90, y: 36, width: 90, alignment: .trailing)
        }
    }
}

private struct UpNextLarge: View {
    let sections: AgendaSections
    let format: UpNextFormat
    let ink: UpNextInk
    /// The height the widget has, header included.
    let height: CGFloat

    var body: some View {
        let days = sections.fitted(
            height: height - UpNextDays.top,
            rowHeight: UpNextRow.height,
            headingHeight: UpNextHeading.height
        )
        ZStack(alignment: .topLeading) {
            UpNextHeader(
                label: format.weekday(sections.today.start),
                labelColor: ink.accent,
                date: format.monthAndDay(sections.today.start),
                trailing: format.time(format.now),
                trailingColor: ink.normal,
                ink: ink,
                x: 16,
                right: 348
            )
            UpNextDays(
                days: days,
                format: format,
                ink: ink,
                x: 16,
                column: 332,
                emptyText: loc("No events today")
            )
        }
    }
}

private struct UpNextExtraLarge: View {
    let sections: AgendaSections
    let format: UpNextFormat
    let ink: UpNextInk
    let height: CGFloat

    /// What the footer of the right column and the space under it take.
    private static let footer: CGFloat = 32

    /// Rows that fit under a header, above the footer of the right column: six in the design.
    private var rows: Int {
        max(Int(((height - UpNextDays.top - Self.footer) / UpNextRow.height).rounded(.down)), 0)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            UpNextHeader(
                label: "\(format.weekday(sections.today.start)) · \(loc("Today").uppercased(with: format.locale))",
                labelColor: ink.accent,
                date: format.monthAndDay(sections.today.start),
                trailing: format.time(format.now),
                trailingColor: ink.normal,
                ink: ink,
                x: 16,
                right: 356
            )
            UpNextDays(
                days: [sections.today.windowed(rows: rows)],
                format: format,
                ink: ink,
                x: 16,
                column: 340,
                emptyText: loc("No events today")
            )
            Rectangle().fill(ink.divider).frame(width: 1, height: height - 32).offset(x: 380, y: 16)
            UpNextHeader(
                label: "\(format.weekday(sections.tomorrow.start)) · \(loc("Tomorrow").uppercased(with: format.locale))",
                labelColor: ink.caption,
                date: format.monthAndDay(sections.tomorrow.start),
                trailing: loc("\(sections.tomorrow.entries.count) events"),
                trailingColor: ink.caption,
                ink: ink,
                x: 404,
                right: 744
            )
            UpNextDays(
                days: [sections.tomorrow.windowed(rows: rows)],
                format: format,
                ink: ink,
                x: 404,
                column: 340,
                emptyText: loc("No events"),
                showsHeadings: false
            )
            Text(loc("Next week: \(sections.nextWeekCount) events"))
                .font(.system(size: 12))
                .foregroundStyle(ink.caption)
                .placed(x: 404, y: height - 32, width: 340)
        }
    }
}
