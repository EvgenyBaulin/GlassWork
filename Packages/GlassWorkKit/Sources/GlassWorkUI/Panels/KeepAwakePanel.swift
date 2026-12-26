import GlassWorkCore
import SwiftUI

/// The click panel of Keep Awake: the switch, how long, and what turns it on by itself. It writes the same module
/// options as the settings page.
struct KeepAwakePanel: View {
    let monitor: SystemMonitor
    @Environment(\.panelActions) private var actions
    @Environment(\.locale) private var locale

    var body: some View {
        let everyday = monitor.everyday
        let options = actions.moduleOptions(.keepAwake)
        // Ticks so that the time left stays true while the panel is open.
        TimelineView(.periodic(from: .now, by: 5)) { _ in
            KeepAwakePanelContent(
                isOn: everyday.isKeepingAwake,
                ends: everyday.keepAwakeEnds,
                reason: everyday.keepAwakeReason,
                length: everyday.keepAwakeLength,
                now: Date(),
                options: options,
                appNames: KeepAwakeTriggers(options: options).apps.map { KeepAwakeApp(bundleID: $0).name },
                locale: locale,
                onSwitch: { isOn in
                    if isOn != everyday.isKeepingAwake {
                        everyday.toggleKeepAwake()
                    }
                },
                onStart: { everyday.startKeepAwake(minutes: $0) },
                setOptions: { change in
                    actions.updateSettings { $0.update(.keepAwake) { change(&$0.options) } }
                }
            )
        }
    }
}

/// The panel from plain values, so a snapshot can draw it.
struct KeepAwakePanelContent: View {
    /// How the other time is picked.
    enum CustomMode: CaseIterable { case length, clock }

    let isOn: Bool
    let ends: Date?
    let reason: KeepAwakeReason?
    let length: Int?
    let now: Date
    let options: [String: String]
    var appNames: [String] = []
    var locale = Locale.current
    var timeZone = TimeZone.current
    var onSwitch: (Bool) -> Void = { _ in }
    var onStart: (Int?) -> Void = { _ in }
    var setOptions: (@escaping (inout [String: String]) -> Void) -> Void = { _ in }
    @State var showsCustom = false
    @State var mode = CustomMode.length
    @State private var hours = 0
    @State private var minutes = 30
    /// Nil until picked: an hour from now.
    @State private var until: Date?
    @Environment(\.panelActions) private var actions
    @Environment(\.hardware) private var hardware

    private var rule: KeepAwakeRule {
        KeepAwakeRule(options: options)
    }

    private var calendar: Calendar {
        var calendar = Calendar.current
        calendar.locale = locale
        calendar.timeZone = timeZone
        return calendar
    }

    var body: some View {
        PanelFrame(module: .keepAwake, subtitle: "") {
            VStack(alignment: .leading, spacing: 12) {
                main
                Divider()
                PanelSection(title: loc("For a while")) {
                    durations
                    custom
                }
                Divider()
                PanelSection(title: loc("Turns on by itself")) {
                    triggers
                }
                Divider()
                display
                caption(loc("Option-click the icon to turn it on or off at once"))
            }
        }
    }

    // MARK: Switch

    private var main: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(loc("Keep the Mac awake")).font(.system(size: 15, weight: .semibold))
                Text(status)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Toggle(loc("Keep the Mac awake"), isOn: Binding(get: { isOn }, set: onSwitch))
                .toggleStyle(.switch)
                .controlSize(.large)
                .labelsHidden()
        }
    }

    var status: String {
        guard isOn else { return loc("Off (keep awake)") }
        if let reason {
            return loc("On by itself: \(Self.inSentence(reason))")
        }
        guard let ends else { return loc("On with no time limit") }
        let left = max(Int((ends.timeIntervalSince(now) / 60).rounded(.up)), 1)
        // The time left moves to the next line as a whole.
        let length = KeepAwakeText.length(left).replacingOccurrences(of: " ", with: "\u{00A0}")
        return loc("On until \(clock(ends)) · \(length) left")
    }

    /// The reason after a colon starts small, unless it starts with a name or an abbreviation.
    static func inSentence(_ reason: KeepAwakeReason) -> String {
        let text = KeepAwakeText.reason(reason)
        if case let .app(name) = reason, text.hasPrefix(name) {
            return text
        }
        guard let first = text.first, !text.dropFirst().prefix(1).contains(where: \.isUppercase) else { return text }
        return first.lowercased() + text.dropFirst()
    }

    private func clock(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, timeZone: timeZone))
    }

    // MARK: For a while

    private var durations: some View {
        VStack(spacing: 8) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(rule.presets.map(Optional.some) + [nil], id: \.self) { minutes in
                    let isActive = isOn && reason == nil && length == (minutes ?? 0)
                    capsule(KeepAwakeText.length(minutes), isActive: isActive) { onStart(minutes) }
                }
            }
            capsule(loc("Other time…"), isActive: false, symbol: showsCustom ? "chevron.up" : "chevron.down") {
                showsCustom.toggle()
            }
        }
    }

    private func capsule(
        _ title: String, isActive: Bool, symbol: String? = nil, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(title)
                if let symbol {
                    Image(systemName: symbol).imageScale(.small)
                }
            }
            .font(.system(size: 12, weight: .semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, 8)
            .foregroundStyle(isActive ? Color.white : Color.primary)
            .frame(maxWidth: .infinity, minHeight: 28)
            .background(
                isActive ? AnyShapeStyle(EverydayButtonStyle.blue) : AnyShapeStyle(.quaternary), in: .capsule
            )
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }

    @ViewBuilder private var custom: some View {
        if showsCustom {
            VStack(alignment: .leading, spacing: 8) {
                SetupSegments(options: CustomMode.allCases, selection: $mode, label: loc("Other time…")) { mode in
                    mode == .length ? loc("For a length") : loc("Until a time")
                }
                HStack(spacing: 10) {
                    switch mode {
                    case .length: lengthPickers
                    case .clock: clockPicker
                    }
                    Spacer(minLength: 0)
                    Button(loc("Turn On"), action: startCustom)
                        .buttonStyle(EverydayButtonStyle())
                        .disabled(customMinutes == nil)
                }
                if customMinutes == nil {
                    caption(loc("From 1 minute to 24 hours"))
                }
            }
            .font(.system(size: 12))
        }
    }

    private var lengthPickers: some View {
        HStack(spacing: 12) {
            Stepper(value: $hours, in: 0 ... 24) {
                Text(loc("\(hours) h")).monospacedDigit()
            }
            Stepper(value: $minutes, in: 0 ... 59) {
                Text(loc("\(minutes) min")).monospacedDigit()
            }
        }
        .fixedSize()
    }

    @ViewBuilder private var clockPicker: some View {
        DatePicker(
            loc("Until a time"),
            selection: Binding(get: { pickedTime }, set: { until = $0 }),
            displayedComponents: .hourAndMinute
        )
        .labelsHidden()
        .fixedSize()
        .environment(\.timeZone, timeZone)
        if let end = clockEnd {
            Text(
                calendar.isDate(end, inSameDayAs: now)
                    ? loc("Until \(clock(end)) today") : loc("Until \(clock(end)) tomorrow")
            )
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
    }

    private var pickedTime: Date {
        until ?? now.addingTimeInterval(3600)
    }

    private var clockEnd: Date? {
        let time = calendar.dateComponents([.hour, .minute], from: pickedTime)
        return KeepAwakeRule.nextClockTime(
            hour: time.hour ?? 0, minute: time.minute ?? 0, after: now, calendar: calendar
        )
    }

    private var customMinutes: Int? {
        switch mode {
        case .length: KeepAwakeRule.customMinutes(hours: hours, minutes: minutes)
        case .clock: clockEnd.map { KeepAwakeRule.minutes(until: $0, from: now) }
        }
    }

    private func startCustom() {
        guard let customMinutes else { return }
        onStart(customMinutes)
        showsCustom = false
    }

    // MARK: By itself

    private var triggers: some View {
        VStack(alignment: .leading, spacing: 10) {
            // A Mac without a battery is always on power, so this would only mean "always".
            if hardware.hasBattery {
                trigger(.power, loc("While charging"), loc("Whenever the charger is plugged in"))
            }
            trigger(.agents, loc("While AI agents work"), loc("For developers: while an AI assistant is coding"))
            trigger(.building, loc("While something is building"), loc("For developers: while a project builds"))
            trigger(.downloads, loc("While downloads run"), loc("A file coming into a download folder"))
            if appNames.isEmpty {
                row(loc("While apps are open"), loc("No apps chosen yet.")) {
                    settingsButton(loc("Choose…"))
                }
            } else {
                trigger(.apps, loc("While apps are open"), appNames.joined(separator: ", "))
            }
            if rule.triggers.schedule.days.isEmpty {
                row(loc("On schedule"), nil) {
                    settingsButton(loc("Set up…"))
                }
            } else {
                trigger(.schedule, loc("On schedule"), scheduleText(rule.triggers.schedule))
            }
        }
    }

    private func trigger(_ trigger: KeepAwakeTrigger, _ title: String, _ note: String) -> some View {
        row(title, note) {
            smallSwitch(title, isOn: Binding(
                get: { rule.triggers.enabled.contains(trigger) },
                set: { isOn in setOptions { $0.setTrigger(trigger, isOn: isOn) } }
            ))
        }
    }

    private func row(_ title: String, _ note: String?, @ViewBuilder accessory: () -> some View) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 12, weight: .medium))
                if let note {
                    caption(note)
                }
            }
            Spacer(minLength: 0)
            accessory()
        }
    }

    private func smallSwitch(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(title, isOn: isOn)
            .toggleStyle(.switch)
            .controlSize(.small)
            .labelsHidden()
    }

    private func settingsButton(_ title: String) -> some View {
        Button(title) { actions.openSettings(.keepAwake) }
            .buttonStyle(.plain)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.tint)
    }

    private func scheduleText(_ schedule: KeepAwakeSchedule) -> String {
        // Weekdays from Monday; 1 is Sunday.
        let week = [2, 3, 4, 5, 6, 7, 1]
        let symbols = calendar.shortStandaloneWeekdaySymbols
        let chosen = week.filter(schedule.days.contains)
        let days: String = if chosen.count == week.count {
            loc("Every day")
        } else if chosen.count > 2, let first = chosen.first, let start = week.firstIndex(of: first),
                  Array(week.dropFirst(start).prefix(chosen.count)) == chosen, let last = chosen.last
        {
            "\(symbols[first - 1])–\(symbols[last - 1])"
        } else {
            chosen.map { symbols[$0 - 1] }.joined(separator: ", ")
        }
        let hours = schedule.startHour == schedule.endHour
            ? loc("All day")
            : String(format: "%02d:00–%02d:00", schedule.startHour, schedule.endHour)
        return "\(days), \(hours)"
    }

    // MARK: Screen

    private var display: some View {
        row(loc("Keep the screen on"), isOn ? loc("Applies from the next time it is turned on") : nil) {
            smallSwitch(loc("Keep the screen on"), isOn: Binding(
                get: { !options.flag(ItemOption.letsDisplaySleep, default: false) },
                set: { keeps in
                    setOptions { $0.setFlag(ItemOption.letsDisplaySleep, to: !keeps, default: false) }
                }
            ))
        }
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
