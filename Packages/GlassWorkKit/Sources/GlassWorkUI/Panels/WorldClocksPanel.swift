import GlassWorkCore
import SwiftUI

/// How far a city is from local time.
enum WorldClockOffset {
    /// `+3 h`, `−8 h`, `+5:30 h`; nothing to say when it is the same time.
    static func text(_ seconds: Int) -> String {
        guard seconds != 0 else { return loc("Same time") }
        let minutes = abs(seconds) / 60
        let clock = minutes % 60 == 0 ? "\(minutes / 60)" : "\(minutes / 60):" + String(format: "%02d", minutes % 60)
        return loc("\(seconds < 0 ? "−" : "+")\(clock) h")
    }
}

struct WorldClocksPanel: View {
    let monitor: SystemMonitor
    /// Fixed by tests; the panel reads the clock itself.
    var fixedNow: Date?
    @State private var query = ""
    @Environment(\.panelActions) private var actions
    private var options: WorldClockOptions { WorldClockOptions(options: actions.moduleOptions(.worldClocks)) }

    private var matches: [String] {
        guard query.count > 1 else { return [] }
        return TimeZone.knownTimeZoneIdentifiers
            .filter { $0.localizedCaseInsensitiveContains(query.replacing(" ", with: "_")) }
            .prefix(6)
            .map(\.self)
    }

    @State private var isAdding = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let store = monitor.everyday
        let cities = store.data.cities
        let count = cities.count
        TimelineView(.periodic(from: .now, by: options.seconds == .show ? 1 : 60)) { timeline in
            PanelFrame(
                module: .worldClocks,
                subtitle: CountedText.choose(count, singular: loc("1 city"), plural: loc("\(count) cities"))
            ) {
                VStack(alignment: .leading, spacing: 0) {
                    KeyboardNavigationRows(Array(cities.enumerated()), id: \.element.id) { index, city in
                        if index > 0 {
                            EverydayDivider(isRow: true).padding(.bottom, 4)
                        }
                        row(city, store: store, now: fixedNow ?? timeline.date).padding(
                            .bottom,
                            index == cities.count - 1 ? 14 : 9
                        )
                    }
                    EverydayDivider().padding(.bottom, 10)
                    footer
                    if isAdding {
                        search(store).padding(.top, 10)
                    }
                }
            }
        }
    }

    /// "+ Add city" on the left, and where the clock format comes from on the right.
    private var footer: some View {
        HStack(spacing: 4) {
            Button {
                isAdding.toggle()
            } label: {
                HStack(spacing: 4) {
                    EverydayGlyph(name: "ClocksPlus", width: 9.33333, height: 9.33333, box: 14)
                    Text(loc("Add city")).font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.blue.asText)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            Spacer(minLength: 8)
            Text(Self.formatSource(now: fixedNow ?? Date(), options: options))
                .font(.system(size: 11))
                .foregroundStyle(EverydayInk(scheme: scheme).caption)
                .lineLimit(1)
        }
    }

    /// "24-hour · from system": the clock style the panel uses, and whether Settings or macOS chose it.
    static func formatSource(now: Date, options: WorldClockOptions = WorldClockOptions()) -> String {
        let afternoon = Calendar.current.date(bySettingHour: 13, minute: 0, second: 0, of: now) ?? now
        let style = Date.FormatStyle(date: .omitted, time: .shortened).regional
            .locale(options.locale(base: RegionalFormat.locale))
        let cycle = afternoon.formatted(style).contains("13") ? loc("24-hour") : loc("12-hour")
        let source = options.format == .system && RegionalFormat.settings
            .timeFormat == .system ? loc("from system") : loc("from Settings")
        return "\(cycle) · \(source)"
    }

    @ViewBuilder
    private func search(_ store: EverydayStore) -> some View {
        TextField(loc("Add a city"), text: $query).textFieldStyle(.roundedBorder)
        KeyboardNavigationRows(matches, id: \.self, activate: { addCity($0, store: store) }) { zone in
            Button(zone.replacing("_", with: " ")) {
                addCity(zone, store: store)
            }
            .buttonStyle(.plain)
            .font(.system(size: 12))
            .padding(.top, 6)
        }
    }

    private func addCity(_ zone: String, store: EverydayStore) {
        let name = zone.split(separator: "/").last.map(String.init) ?? zone
        let city = WorldCity(name: name.replacing("_", with: " "), timeZone: zone)
        store.update { if !$0.cities.contains(where: { $0.id == city.id }) { $0.cities.append(city) } }
        query = ""
        isAdding = false
    }

    /// "Local · Mon", "−3 h · Mon": how far the city is from here, and its day of the week.
    private func detail(_ city: WorldCity, now: Date) -> String {
        var weekday = Date.FormatStyle().weekday(.abbreviated).regional
        weekday.timeZone = city.localOrZone
        let offset = city.localOrZone.identifier == TimeZone.current.identifier
            ? loc("Local")
            : WorldClockOffset.text(city.offset(at: now))
        var parts: [String] = []
        if options.showsOffset { parts.append(offset) }
        if options.showsDate { parts.append(now.formatted(weekday)) }
        if options.showsWorkingHours {
            parts
                .append(
                    options
                        .isWorking(at: now, zone: city.localOrZone) ? loc("Working hours") :
                        loc("Outside working hours")
                )
        }
        return parts.joined(separator: " · ")
    }

    private func row(_ city: WorldCity, store: EverydayStore, now: Date) -> some View {
        let ink = EverydayInk(scheme: scheme)
        let zone = city.localOrZone
        var calendar = Calendar.current
        calendar.timeZone = zone
        let isDay = (7 ..< 20).contains(calendar.component(.hour, from: now))
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(options.showsLabels ? options.label(for: city) : "").font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(ink.strong)
                Text(detail(city, now: now)).font(.system(size: 11)).foregroundStyle(ink.normal)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            if isDay {
                EverydayGlyph(name: "ClocksSun", width: 14.6667, height: 14.6667, box: 16)
            } else {
                EverydayGlyph(
                    name: "ClocksMoon", width: 11.571, height: 11.571, box: 16, shift: CGSize(
                        width: 0.215,
                        height: -0.215
                    )
                )
            }
            Text(options.timeText(at: now, zone: zone))
                .font(.system(size: 24, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(ink.strong)
                .lineLimit(1)
        }
        .frame(height: 36)
        .contentShape(.rect)
        .contextMenu {
            Button(loc("Move up")) { store.update { $0.moveCity(city.id, by: -1) } }
                .disabled(store.data.cities.first?.id == city.id)
            Button(loc("Move down")) { store.update { $0.moveCity(city.id, by: 1) } }
                .disabled(store.data.cities.last?.id == city.id)
            Divider()
            Button(loc("Remove"), role: .destructive) {
                store.update { $0.cities.removeAll { $0.id == city.id } }
            }
        }
    }
}
