import GlassWorkCore
import SwiftUI

/// Shown until the user allows access; nothing is requested before this button is clicked.
struct AccessRequest: View {
    let title: String
    let access: DataAccess
    let request: () -> Void
    /// Opens the matching Privacy & Security page; shown only once access was denied.
    var openSettings: (() -> Void)?

    var body: some View {
        VStack(spacing: 8) {
            Text(title).font(.system(size: 13)).multilineTextAlignment(.center)
            if access == .denied {
                Text(loc("Allow GlassWork in System Settings → Privacy & Security"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                if let openSettings {
                    Button(loc("Open Privacy Settings"), action: openSettings)
                }
            } else {
                Button(loc("Allow Access"), action: request)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 90)
    }
}

/// The Privacy & Security pages the agenda panels send a denied user to.
enum AgendaPrivacy {
    static let calendars = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")
    static let reminders = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders")
}

struct AgendaRow: View {
    let event: AgendaEvent
    let detail: String

    var body: some View {
        HStack(spacing: 8) {
            Capsule().fill(Color(hex: event.calendarColor)).frame(width: 3, height: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                Text(detail).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            if let url = event.callURL {
                // A link, because a plain button does nothing inside a system widget.
                Link(loc("Join"), destination: url).buttonStyle(.bordered).controlSize(.small)
            }
        }
    }
}

private func timeRange(_ event: AgendaEvent) -> String {
    guard !event.isAllDay else { return loc("All day") }
    let style = Date.FormatStyle(date: .omitted, time: .shortened).regional
    return "\(event.start.formatted(style)) – \(event.end.formatted(style))"
}

struct CalendarPanel: View {
    let monitor: SystemMonitor
    @Environment(\.panelActions) private var actions

    var body: some View {
        let agenda = monitor.agenda
        CalendarPanelContent(
            access: agenda.eventsAccess,
            isLoaded: agenda.eventsLoaded,
            events: agenda.events,
            now: Date(),
            request: { Task { await agenda.requestEventsAccess() } },
            openSettings: { AgendaPrivacy.calendars.map(actions.openURL) }
        )
    }
}

/// The Calendar panel for a list of events at one moment: what is left of today, then tomorrow's first event.
struct CalendarPanelContent: View {
    let access: DataAccess
    let isLoaded: Bool
    let events: [AgendaEvent]
    let now: Date
    let request: () -> Void
    var openSettings: (() -> Void)?
    @Environment(\.panelActions) private var actions

    var body: some View {
        let calendar = Calendar.current
        // Events that are over leave the list, so it starts with what is on now.
        let today = events.filter { calendar.isDate($0.start, inSameDayAs: now) && $0.end > now }
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: now).flatMap { day in
            events.first { calendar.isDate($0.start, inSameDayAs: day) }
        }
        PanelFrame(
            module: .calendar,
            subtitle: now.formatted(Date.FormatStyle().weekday(.abbreviated).day().month(.abbreviated).regional),
            footerTitle: loc("Open Calendar"),
            footerAction: { actions.openApp("com.apple.iCal") }
        ) {
            CalendarAgenda(
                access: access,
                isLoaded: isLoaded,
                today: today,
                tomorrow: tomorrow,
                now: now,
                request: request,
                openSettings: openSettings,
                open: { actions.openApp("com.apple.iCal") }
            )
        }
    }
}

/// What the Calendar panel shows for each state of access and loading.
struct CalendarAgenda: View {
    let access: DataAccess
    let isLoaded: Bool
    let today: [AgendaEvent]
    let tomorrow: AgendaEvent?
    var now = Date()
    let request: () -> Void
    var openSettings: (() -> Void)?
    /// Opens Calendar when an event is clicked.
    var open: () -> Void = {}
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if access != .granted {
            AccessRequest(
                title: loc("See your events here"),
                access: access,
                request: request,
                openSettings: openSettings
            )
        } else if !isLoaded {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(loc("Loading…")).foregroundStyle(.secondary).font(.system(size: 12))
            }
            .frame(maxWidth: .infinity, minHeight: 60)
        } else {
            list
        }
    }

    /// The first event still to start that shows a countdown, which the design marks in red.
    private var accented: AgendaEvent.ID? {
        today.first { $0.start > now && $0.callURL == nil }?.id
    }

    @ViewBuilder
    private var list: some View {
        if today.isEmpty {
            nothingLeft
        } else {
            days
        }
    }

    /// Nothing left today: a calm message, and tomorrow's first event on a card.
    private var nothingLeft: some View {
        let ink = EverydayInk(scheme: scheme)
        return VStack(spacing: 0) {
            EverydayGlyph(name: "CalendarEmpty", width: 30, height: 30, box: 36, color: ink.strong)
                .padding(.top, 8)
            Text(loc("Nothing else today"))
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(ink.strong)
                .padding(.top, 12)
            Text(loc("Enjoy the free evening."))
                .font(.system(size: 12))
                .foregroundStyle(ink.normal)
                .padding(.top, 6)
            if let tomorrow {
                Button(action: open) {
                    HStack(spacing: 9) {
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(Color(hex: tomorrow.calendarColor))
                            .frame(width: 3, height: 36)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(loc("Tomorrow · \(tomorrow.title)"))
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(ink.strong)
                            Text(tomorrowDetail(tomorrow)).font(.system(size: 11)).foregroundStyle(ink.normal)
                        }
                        .lineLimit(1)
                        .frame(height: 36, alignment: .top)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(ink.strong.opacity(0x12 / 255), in: .rect(cornerRadius: 10))
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .keyboardNavigationItem(tomorrow.id, activate: open)
                .padding(.top, 41)
            }
        }
        .frame(maxWidth: .infinity)
    }

    /// "Tue 10:00 – 11:00 · Room 4".
    private func tomorrowDetail(_ event: AgendaEvent) -> String {
        let day = event.start.formatted(Date.FormatStyle().weekday(.abbreviated).regional)
        let times = event.isAllDay ? loc("All day") : timeRange(event)
        guard let place = event.location, !place.isEmpty else { return "\(day) \(times)" }
        return "\(day) \(times) · \(place)"
    }

    private var days: some View {
        VStack(alignment: .leading, spacing: 0) {
            EverydayCaps(title: loc("Today")).padding(.bottom, 6)
            VStack(alignment: .leading, spacing: 12) {
                KeyboardNavigationRows(today, activate: { _ in open() }) { event in
                    CalendarEventRow(
                        event: event,
                        detail: detail(event),
                        trailing: trailing(event),
                        isAccented: event.id == accented,
                        isCurrent: event.start <= now,
                        open: open
                    )
                }
            }
            if let tomorrow {
                EverydayDivider().padding(.top, 14).padding(.bottom, 11)
                EverydayCaps(title: loc("Tomorrow")).padding(.bottom, 6)
                CalendarEventRow(
                    event: tomorrow,
                    detail: detail(tomorrow),
                    trailing: tomorrowLabel(tomorrow),
                    isAccented: false,
                    isCurrent: false,
                    open: open
                )
                .keyboardNavigationItem(tomorrow.id, activate: open)
            }
        }
    }

    /// "9:30 – 9:45 · ends in 4 min" for what is on now, else the times and the place.
    private func detail(_ event: AgendaEvent) -> String {
        let times = event.start == event.end && !event.isAllDay
            ? event.start.formatted(Date.FormatStyle(date: .omitted, time: .shortened).regional)
            : timeRange(event)
        if event.start <= now, event.end > now {
            return "\(times) · " + loc("ends in \(AgendaPanelText.duration(event.end.timeIntervalSince(now)))")
        }
        guard let place = event.location, !place.isEmpty else { return times }
        return "\(times) · \(place)"
    }

    private func trailing(_ event: AgendaEvent) -> String? {
        guard event.start > now else { return nil }
        return loc("in \(AgendaPanelText.duration(event.start.timeIntervalSince(now)))")
    }

    /// "Tue 10:00", or the weekday alone for an all-day event.
    private func tomorrowLabel(_ event: AgendaEvent) -> String {
        let day = event.start.formatted(Date.FormatStyle().weekday(.abbreviated).regional)
        guard !event.isAllDay else { return day }
        return "\(day) \(event.start.formatted(Date.FormatStyle(date: .omitted, time: .shortened).regional))"
    }
}

/// Durations in the agenda panels: "4 min", "2 hr 9 min".
enum AgendaPanelText {
    static func duration(_ interval: TimeInterval) -> String {
        let span = AgendaDuration(interval)
        var parts: [String] = []
        if span.hours > 0 {
            parts.append(loc("\(span.hours) hr"))
        }
        if span.minutes > 0 || span.hours == 0 {
            parts.append(loc("\(span.minutes) min"))
        }
        return parts.joined(separator: " ")
    }
}

/// One event: the calendar's colour, the title and the times, and Join for a call or how long until it starts.
struct CalendarEventRow: View {
    let event: AgendaEvent
    let detail: String
    let trailing: String?
    let isAccented: Bool
    let isCurrent: Bool
    let open: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let ink = EverydayInk(scheme: scheme)
        HStack(spacing: 0) {
            Button(action: open) {
                HStack(spacing: 9) {
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(Color(hex: event.calendarColor))
                        .frame(width: 3, height: 36)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(event.title)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(ink.strong)
                        Text(detail).font(.system(size: 11)).foregroundStyle(ink.normal)
                    }
                    .lineLimit(1)
                    .frame(height: 36, alignment: .top)
                    Spacer(minLength: 8)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            if let url = event.callURL {
                // A link, because a plain button does nothing inside a system widget.
                Link(loc("Join"), destination: url).buttonStyle(EverydayButtonStyle())
            } else if let trailing {
                Text(trailing)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isAccented ? Palette.red.asText : ink.normal)
                    .lineLimit(1)
            }
        }
        .frame(height: 36)
        .background {
            if isCurrent {
                RoundedRectangle(cornerRadius: 10)
                    .fill(ink.fill)
                    .padding(.horizontal, -6)
                    .padding(.vertical, -5)
            }
        }
    }
}

struct EndsInPanel: View {
    let monitor: SystemMonitor
    @Environment(\.panelActions) private var actions

    private var options: [String: String] {
        actions.moduleOptions(.endsIn)
    }

    var body: some View {
        let agenda = monitor.agenda
        EndsInPanelContent(
            access: agenda.eventsAccess,
            events: agenda.events,
            now: Date(),
            includeAllDay: true,
            includeDeclined: true,
            warnMinutes: options.number(ItemOption.warnMinutes, default: 5),
            request: { Task { await agenda.requestEventsAccess() } },
            openSettings: { AgendaPrivacy.calendars.map(actions.openURL) }
        )
    }
}

/// The Ends In panel for a list of events at one moment: what is on now, soonest end first, then what is next.
struct EndsInPanelContent: View {
    let access: DataAccess
    let events: [AgendaEvent]
    let now: Date
    var includeAllDay = false
    var includeDeclined = false
    var warnMinutes = 5
    let request: () -> Void
    var openSettings: (() -> Void)?
    @Environment(\.panelActions) private var actions
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let state = EndsInState(events: events, at: now, includeAllDay: includeAllDay, includeDeclined: includeDeclined)
        PanelFrame(module: .endsIn, subtitle: loc("\(state.current.count) now")) {
            if access != .granted {
                AccessRequest(
                    title: loc("See your events here"),
                    access: access,
                    request: request,
                    openSettings: openSettings
                )
            } else if state.current.isEmpty {
                free(state)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 16) {
                        KeyboardNavigationRows(state.current, activate: { event in
                            if let url = event.callURL { actions.openURL(url) }
                        }) { row($0) }
                    }
                    if let next = state.next {
                        EverydayDivider().padding(.top, 16).padding(.bottom, 11)
                        EverydayCaps(title: loc("Next"), opacity: 0x73 / 255).padding(.bottom, 5)
                        nextRow(next).keyboardNavigationItem(next.id)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func free(_ state: EndsInState) -> some View {
        let ink = EverydayInk(scheme: scheme)
        VStack(alignment: .leading, spacing: 0) {
            VStack(spacing: 2) {
                Text(freeText(state))
                    .font(.system(size: 28, weight: .heavy, design: .rounded))
                    .foregroundStyle(ink.strong)
                Text(freeDetail(state)).font(.system(size: 12)).foregroundStyle(ink.normal)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity)
            .padding(.top, 16)
            if let next = state.next {
                EverydayCaps(title: loc("Next"), opacity: 0x73 / 255).padding(.top, 21).padding(.bottom, 6)
                HStack(spacing: 9) {
                    RoundedRectangle(cornerRadius: 1.5).fill(Color(hex: next.calendarColor)).frame(width: 3, height: 36)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(next.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(ink.strong)
                        Text(timeRange(next)).font(.system(size: 11)).foregroundStyle(ink.normal)
                    }
                    .lineLimit(1)
                    .frame(height: 36, alignment: .top)
                    Spacer(minLength: 0)
                }
                .keyboardNavigationItem(next.id)
            }
        }
    }

    /// "No event right now · 5 hr 19 min free".
    private func freeDetail(_ state: EndsInState) -> String {
        guard let next = state.next else { return loc("No event right now") }
        return loc("No event right now") + " · "
            + loc("\(AgendaPanelText.duration(next.start.timeIntervalSince(now))) free")
    }

    private func freeText(_ state: EndsInState) -> String {
        guard let next = state.next else { return loc("Free all day") }
        return loc("Free until \(next.start.timeText)")
    }

    private func row(_ event: AgendaEvent) -> some View {
        let ink = EverydayInk(scheme: scheme)
        let remaining = event.end.timeIntervalSince(now)
        let tint: Color = switch EndsInUrgency(remaining: remaining, warnAt: TimeInterval(warnMinutes * 60)) {
        case .normal: ink.strong
        case .soon: Palette.orange
        case .lastMinute: Palette.red
        }
        return HStack(alignment: .top, spacing: 9) {
            RoundedRectangle(cornerRadius: 1.5).fill(Color(hex: event.calendarColor)).frame(width: 3, height: 58)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(event.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(ink.strong)
                        Text(timeRange(event)).font(.system(size: 11)).foregroundStyle(ink.normal)
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                    if let url = event.callURL {
                        Link(loc("Join"), destination: url).buttonStyle(EverydayButtonStyle()).padding(.top, 4)
                    }
                    Text(AgendaPanelText.duration(remaining))
                        .font(.system(size: 22, weight: .heavy, design: .rounded))
                        .foregroundStyle(tint.asText)
                        .lineLimit(1)
                        .padding(.top, 2)
                }
                .frame(height: 46, alignment: .top)
                ThinBar(value: event.progress(at: now), tint: Color(hex: event.calendarColor))
            }
        }
        .frame(height: 58, alignment: .top)
    }

    /// The event after the current ones: when, and how long until it starts.
    private func nextRow(_ event: AgendaEvent) -> some View {
        let ink = EverydayInk(scheme: scheme)
        let detail = "\(timeRange(event)) · " +
            loc("in \(AgendaPanelText.duration(event.start.timeIntervalSince(now)))")
        return HStack(spacing: 9) {
            RoundedRectangle(cornerRadius: 1.5).fill(Color(hex: event.calendarColor)).frame(width: 3, height: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(event.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(ink.strong)
                Text(detail).font(.system(size: 11)).foregroundStyle(ink.normal)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
        }
    }
}
