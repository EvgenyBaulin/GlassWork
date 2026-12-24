import GlassWorkCore
import SwiftUI

struct DatePanel: View {
    let monitor: SystemMonitor
    /// Set by tests, which need the same month on every run.
    var moment: Date?
    /// Set by tests in place of what the Calendar app has: calendar colours by day of the shown month.
    var eventColours: [Int: [String]]?
    @Environment(\.panelActions) private var actions
    @Environment(\.colorScheme) private var scheme
    @State private var loadedColours: [Int: [String]] = [:]
    /// Months away from today's, moved with the arrows.
    @State private var offset = 0

    var body: some View {
        let now = moment ?? Date()
        let calendar = RegionalFormat.calendar
        let month = calendar.date(byAdding: .month, value: offset, to: now) ?? now
        let ink = EverydayInk(scheme: scheme)
        let week = DateItemText(options: actions.moduleOptions(.date)).week(of: now)
        let day = calendar.ordinality(of: .day, in: .year, for: now) ?? 1
        let days = calendar.range(of: .day, in: .year, for: now)?.count ?? 365
        PanelFrame(
            module: .date,
            subtitle: "",
            footerTitle: loc("Open Calendar"),
            footerAction: { actions.openApp("com.apple.iCal") }
        ) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 0) {
                    Text(month.formatted(Date.FormatStyle().month(.wide).year().regional))
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(ink.strong)
                    Spacer(minLength: 8)
                    navigation
                }
                DatePanelGrid(
                    month: month,
                    today: offset == 0 ? now : nil,
                    eventColours: offset == 0 ? eventColours ?? loadedColours : eventColours == nil ? loadedColours :
                        [:]
                )
                .padding(.top, 13)
                Text(loc("Week \(week) · Day \(day) of \(days)"))
                    .font(.system(size: 11))
                    .foregroundStyle(ink.caption)
                    .padding(.top, 20)
            }
        }
        .task(id: offset) {
            if eventColours == nil {
                loadedColours = monitor.agenda.eventColours(in: month)
            }
        }
    }

    /// "‹ Today ›": a month back, back to this month, a month on.
    private var navigation: some View {
        HStack(spacing: 6) {
            Button { offset -= 1 } label: { navigationChevron("chevron.left") }
                .help(loc("Previous month"))
                .accessibilityLabel(loc("Previous month"))
            Button { offset = 0 } label: {
                Text(loc("Today")).font(.system(size: 11, weight: .medium)).foregroundStyle(Palette.red.asText)
            }
            Button { offset += 1 } label: { navigationChevron("chevron.right") }
                .help(loc("Next month"))
                .accessibilityLabel(loc("Next month"))
        }
        .buttonStyle(.plain)
    }

    /// A system chevron as in System Settings: semibold, small, secondary.
    private func navigationChevron(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.secondary)
            .frame(width: 16, height: 16)
            .contentShape(.rect)
    }
}

/// The Date panel's month: ISO weeks on the left, days of the next and last month faded, weekends dimmer, today on a
/// red circle, and up to three dots in calendar colours under days with events.
struct DatePanelGrid: View {
    let month: Date
    /// Marked when it falls in the shown month.
    let today: Date?
    var eventColours: [Int: [String]] = [:]
    @Environment(\.colorScheme) private var scheme

    private struct Cell: Identifiable {
        let id: Int
        let number: Int
        let isInMonth: Bool
        let isWeekend: Bool
    }

    var body: some View {
        let ink = EverydayInk(scheme: scheme)
        let calendar = RegionalFormat.calendar
        let rows = MonthRows.rows(for: month, calendar: calendar)
        let todayNumber = today.map { calendar.component(.day, from: $0) }
        let currentWeek = today
            .flatMap { date in rows.first { $0.days.contains(calendar.component(.day, from: date)) }?.week }
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 0) {
                Text(loc("W"))
                    .foregroundStyle(ink.faint)
                    .frame(width: 28)
                ForEach(Array(weekdaySymbols(calendar).enumerated()), id: \.offset) { index, symbol in
                    Text(symbol)
                        .foregroundStyle(isWeekend(column: index, calendar: calendar) ? ink.faint : ink.caption)
                        .frame(maxWidth: .infinity)
                }
            }
            .font(.system(size: 10, weight: .semibold))
            VStack(spacing: 10) {
                ForEach(Array(cells(rows, calendar: calendar).enumerated()), id: \.offset) { index, row in
                    HStack(spacing: 0) {
                        Text("\(rows[index].week)")
                            .font(.system(size: 11, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(rows[index].week == currentWeek ? Palette.red.asText : ink.caption)
                            .frame(width: 28, height: 24)
                            .background(ink.strong.opacity(0x0F / 255), in: .rect(cornerRadius: 6))
                        ForEach(row) { cell in
                            day(cell, isToday: cell.isInMonth && cell.number == todayNumber, ink: ink)
                                .frame(maxWidth: .infinity)
                        }
                    }
                }
            }
        }
        .padding(.leading, -4)
    }

    private func day(_ cell: Cell, isToday: Bool, ink: EverydayInk) -> some View {
        let colour: Color = if isToday {
            .white
        } else if !cell.isInMonth {
            ink.ghost
        } else if cell.isWeekend {
            ink.normal
        } else {
            ink.strong
        }
        return Text("\(cell.number)")
            .font(.system(size: 13, weight: isToday ? .bold : .medium))
            .monospacedDigit()
            .foregroundStyle(colour)
            .frame(width: 26, height: 26)
            .background {
                if isToday {
                    Circle().fill(Palette.red)
                }
            }
            .frame(height: 24)
            .overlay(alignment: .bottom) {
                if cell.isInMonth, let dots = eventColours[cell.number], !dots.isEmpty {
                    HStack(spacing: 2) {
                        ForEach(dots, id: \.self) { Circle().fill(Color(hex: $0)).frame(width: 3, height: 3) }
                    }
                    .offset(y: 4)
                }
            }
    }

    /// One-letter weekday names, starting on the week's first day.
    private func weekdaySymbols(_ calendar: Calendar) -> [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let first = calendar.firstWeekday - 1
        return Array(symbols[first...] + symbols[..<first])
    }

    private func isWeekend(column: Int, calendar: Calendar) -> Bool {
        let weekday = (calendar.firstWeekday - 1 + column) % 7 + 1
        return weekday == 1 || weekday == 7
    }

    /// Each row's seven days, with the days of the months around filled in.
    private func cells(_ rows: [MonthRow], calendar: Calendar) -> [[Cell]] {
        let count = calendar.range(of: .day, in: .month, for: month)?.count ?? 30
        let previous = calendar.date(byAdding: .month, value: -1, to: month)
            .flatMap { calendar.range(of: .day, in: .month, for: $0)?.count } ?? 30
        let leading = rows.first?.days.prefix { $0 == nil }.count ?? 0
        var index = 0
        return rows.map { row in
            row.days.enumerated().map { column, day in
                defer { index += 1 }
                let number = day ?? (index < leading ? previous - leading + 1 + index : index - leading - count + 1)
                return Cell(
                    id: index,
                    number: number,
                    isInMonth: day != nil,
                    isWeekend: isWeekend(column: column, calendar: calendar)
                )
            }
        }
    }
}
