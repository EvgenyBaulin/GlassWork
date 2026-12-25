import GlassWorkCore
import SwiftUI

extension WeatherCondition {
    var title: String {
        switch self {
        case .clear: loc("Clear")
        case .partlyCloudy: loc("Partly cloudy")
        case .cloudy: loc("Cloudy")
        case .fog: loc("Fog")
        case .drizzle: loc("Drizzle")
        case .rain: loc("Rain")
        case .freezingRain: loc("Freezing rain")
        case .snow: loc("Snow")
        case .showers: loc("Showers")
        case .snowShowers: loc("Snow showers")
        case .thunderstorm: loc("Thunderstorm")
        case .unknown: "—"
        }
    }

    /// Fixed colors for a glyph, as in the design: sun warm, rain cool, cloud neutral.
    var tint: Color {
        switch self {
        case .clear, .partlyCloudy: Palette.yellow
        case .drizzle, .rain, .showers, .freezingRain, .thunderstorm: Palette.cyan
        default: .secondary
        }
    }
}

/// The weather glyphs the design draws (sun, sun with cloud, cloud, rain); the conditions it has no glyph for keep
/// the system symbol in the same colour.
struct WeatherGlyph: View {
    let condition: WeatherCondition
    let isDay: Bool
    let size: CGFloat

    private var drawn: (PanelGlyph.Kind, Color)? {
        switch condition {
        case .clear where isDay: (.sun, Palette.yellow)
        case .partlyCloudy where isDay: (.cloudSun, Palette.yellow)
        case .cloudy: (.cloud, .primary)
        case .drizzle, .rain, .showers: (.rain, Palette.cyan)
        default: nil
        }
    }

    var body: some View {
        if let (kind, color) = drawn {
            PanelGlyph(kind: kind, box: size, color: color)
        } else {
            Image(systemName: condition.symbol(isDay: isDay))
                .font(.system(size: size * 0.8))
                .foregroundStyle(condition.tint)
                .frame(width: size, height: size)
        }
    }
}

extension UVLevel {
    var title: String {
        switch self {
        case .low: loc("Low")
        case .moderate: loc("Moderate")
        case .high: loc("High")
        case .veryHigh: loc("Very high")
        case .extreme: loc("Extreme")
        }
    }
}

extension Format {
    /// When data is from. The time alone would make yesterday's forecast look like today's.
    static func dataTime(_ date: Date, now: Date) -> String {
        Calendar.current.isDate(date, inSameDayAs: now)
            ? date.timeText
            : date.formatted(.dateTime.weekday().day().month().hour().minute().regional)
    }

    static func windSpeed(_ metresPerSecond: Double) -> String {
        Measurement(value: metresPerSecond, unit: UnitSpeed.metersPerSecond).formatted(
            .measurement(width: .abbreviated, usage: .wind, numberFormatStyle: .number.precision(.fractionLength(0)))
        )
    }
}

/// Today and the week ahead for one place, or the list of places.
struct WeatherPanel: View {
    let store: WeatherStore
    var now: Date?
    @State private var isEditing = false
    @State private var selectedID: WeatherPlace.ID?
    @Environment(\.panelActions) private var actions

    private var shown: WeatherReport? {
        selectedID.flatMap { id in store.reports.first { $0.place.id == id } } ?? store.primaryReport
    }

    var body: some View {
        PanelFrame(
            module: .weather,
            subtitle: subtitle,
            // With no place yet the panel itself offers to choose a city, so the footer would repeat it.
            footerTitle: isEditing ? loc("Done") : store.places.isEmpty ? nil : loc("Locations"),
            footerAction: { isEditing.toggle() }
        ) {
            if isEditing {
                WeatherLocations(store: store) { place in
                    selectedID = place.id
                    isEditing = false
                }
            } else if store.places.isEmpty {
                firstRun
            } else {
                forecast
                Text(loc("Data: Open-Meteo")).font(.system(size: 10)).foregroundStyle(.tertiary)
            }
        }
    }

    private var subtitle: String {
        // When the data is old the banner says from when, with more room than this line has.
        guard !isEditing, !store.isStale, let shown else { return "" }
        return loc("Updated \(Format.dataTime(shown.fetchedAt, now: now ?? Date()))")
    }

    /// Nothing happens until the user chooses, so macOS is not asked for the position on its own.
    private var firstRun: some View {
        PanelEmptyState(
            symbol: "location",
            title: loc("Use your current location?"),
            message: loc("Your location is used only to ask Open-Meteo for the forecast.")
        ) {
            Button(loc("Allow Location")) {
                actions.updateSettings { $0.weather.useCurrentLocation = true }
            }
            .buttonStyle(.borderedProminent)
            Button(loc("Use a city instead")) { isEditing = true }
                .buttonStyle(.plain)
                .foregroundStyle(Palette.blue.asText)
                .font(.system(size: 12))
        }
    }

    @ViewBuilder
    private var forecast: some View {
        banner
        if let shown {
            WeatherForecast(report: shown, isStale: store.isStale, options: store.settings.options)
        } else if store.status == .loading || store.status == .idle {
            ProgressView().controlSize(.small).frame(maxWidth: .infinity).padding(.vertical, 40)
        }
    }

    @ViewBuilder
    private var banner: some View {
        let last = shown.map { Format.dataTime($0.fetchedAt, now: now ?? Date()) }
        if store.locationStatus == .denied {
            PanelBanner(
                symbol: "location.slash",
                title: loc("Location is off"),
                message: loc("Allow GlassWork in System Settings, or add a city.")
            )
        }
        switch store.status {
        case .offline:
            PanelBanner(
                symbol: "icloud.slash",
                title: loc("You’re offline"),
                message: last.map { loc("Showing data from \($0)") } ?? loc("No saved forecast yet"),
                actionTitle: loc("Retry"),
                action: retry
            )
        case .failed:
            PanelBanner(
                symbol: "exclamationmark.triangle",
                title: loc("Forecast unavailable"),
                message: last.map { loc("Showing data from \($0)") } ?? loc("Open-Meteo did not answer"),
                actionTitle: loc("Try again"),
                action: retry
            )
        default:
            EmptyView()
        }
    }

    private func retry() {
        Task { await store.retry() }
    }
}

/// Everything shown for one report. Times read in the place's own zone.
struct WeatherForecast: View {
    let report: WeatherReport
    var isStale = false
    var options = WeatherOptions()
    @State private var hoveredDay: Date?

    init(
        report: WeatherReport,
        isStale: Bool = false,
        hoveredDay: Date? = nil,
        options: WeatherOptions = WeatherOptions()
    ) {
        self.report = report
        self.isStale = isStale
        self.options = options
        _hoveredDay = State(initialValue: hoveredDay)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            summary
            if !isStale {
                details
            }
            if options.hourCount(capacity: 7) > 0 { hours }
            if !isStale, options.dayCount(capacity: 7) > 0 {
                days
            }
        }
    }

    private var summary: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(placeName).font(.system(size: 17, weight: .semibold)).lineLimit(1)
                Text(conditionLine).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            WeatherGlyph(condition: report.current.condition, isDay: report.current.isDay, size: 30)
            Text(options.degrees(report.current.temperature))
                .font(.system(size: 46, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
        }
        .opacity(isStale ? 0.6 : 1)
    }

    private var placeName: String {
        report.place.isCurrentLocation ? loc("Current location") : report.place.name
    }

    private var conditionLine: String {
        guard let today = report.days.first else { return report.current.condition.title }
        let high = options.degrees(today.high)
        let low = options.degrees(today.low)
        return "\(report.current.condition.title) · \(loc("H \(high)  L \(low)"))"
    }

    private var details: some View {
        HStack(alignment: .top) {
            if options.showsPrecipitation, let amount = report.hours.first?.precipitation {
                detail(loc("Precipitation"), options.precipitationText(amount))
            }
            if options.showsFeelsLike { detail(loc("Feels"), options.degrees(report.current.feelsLike)) }
            if options.showsWind { detail(loc("Wind"), options.windSpeed(report.current.windSpeed)) }
            if options.showsHumidity { detail(loc("Humidity"), Format.percent(report.current.humidity / 100)) }
            let index = Int(report.current.uvIndex.rounded())
            if options.showsUV { detail(loc("UV"), "\(index) \(UVLevel(index: report.current.uvIndex).title)") }
        }
    }

    private func detail(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 10)).foregroundStyle(.secondary)
            Text(value).font(.system(size: 12, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var hours: some View {
        HStack(spacing: 0) {
            KeyboardNavigationRows(
                Array(report.hours.prefix(options.hourCount(capacity: 7)).enumerated()),
                id: \.element.id,
                columns: 7
            ) { index, hour in
                VStack(spacing: 0) {
                    Text(index == 0 && !isStale ? loc("Now") : hourLabel(hour.date))
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                    WeatherGlyph(condition: hour.condition, isDay: hour.isDay, size: 18).padding(.top, 8)
                    Text(options.degrees(hour.temperature))
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.top, 10)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.top, 10)
        .padding(.bottom, 13)
        .background(.white.opacity(0.07), in: .rect(cornerRadius: 12))
        .opacity(isStale ? 0.6 : 1)
    }

    private func hourLabel(_ date: Date) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .omitted).hour(.defaultDigits(amPM: .omitted)).regional
        style.timeZone = report.zone
        return date.formatted(style)
    }

    private var days: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text((options.dayCount(capacity: 7) == 7 ? loc("7-day forecast") : loc("Daily forecast")).uppercased())
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.4)
                .foregroundStyle(.secondary)
            VStack(spacing: 10) {
                KeyboardNavigationRows(
                    Array(report.days.prefix(options.dayCount(capacity: 7)).enumerated()),
                    id: \.element.id
                ) { index, day in
                    dayRow(day, isToday: index == 0)
                        .zIndex(hoveredDay == day.date ? 1 : 0)
                }
            }
        }
    }

    private func dayRow(_ day: DayForecast, isToday: Bool) -> some View {
        HStack(spacing: 8) {
            Text(isToday ? loc("Today") : dayLabel(day.date))
                .font(.system(size: 12, weight: .medium))
                .frame(width: 48, alignment: .leading)
                .lineLimit(1)
            WeatherGlyph(condition: day.condition, isDay: true, size: 16)
            Text(options.degrees(day.low))
                .font(.system(size: 12))
                .foregroundStyle(.primary.opacity(0.5))
                .frame(width: 34, alignment: .trailing)
            DayRangeBar(
                low: day.low,
                high: day.high,
                scale: report.temperatureRange ?? day.low ... max(day.high, day.low + 1),
                current: isToday ? report.current.temperature : nil,
                isDimmed: hoveredDay != nil && hoveredDay != day.date
            )
            Text(options.degrees(day.high))
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 28, alignment: .trailing)
        }
        .contentShape(.rect)
        .onHover { isInside in
            hoveredDay = isInside ? day.date : hoveredDay == day.date ? nil : hoveredDay
        }
        .overlay(alignment: .topTrailing) {
            if hoveredDay == day.date {
                tooltip(day).offset(y: -58).allowsHitTesting(false)
            }
        }
        .animation(.easeOut(duration: 0.15), value: hoveredDay)
    }

    private func tooltip(_ day: DayForecast) -> some View {
        var style = Date.FormatStyle(date: .abbreviated, time: .omitted)
        style.timeZone = report.zone
        return ChartTooltip(
            date: day.date,
            rows: [
                .init(id: "high", title: loc("Highest"), value: options.degrees(day.high), color: Palette.orange),
                .init(id: "low", title: loc("Lowest"), value: options.degrees(day.low), color: Palette.cyan),
            ],
            dateStyle: style
        )
        .fixedSize()
    }

    private func dayLabel(_ date: Date) -> String {
        var style = Date.FormatStyle().weekday(.abbreviated)
        style.timeZone = report.zone
        return date.formatted(style)
    }
}

/// City search and the list of places. The first place shows in the menu bar.
struct WeatherLocations: View {
    let store: WeatherStore
    let onSelect: (WeatherPlace) -> Void
    @State private var query = ""
    @State private var results: [WeatherPlace] = []
    @State private var searchFailed = false
    @Environment(\.panelActions) private var actions

    private static let rowHeight: CGFloat = 44

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField(loc("Search for a city"), text: $query)
                .textFieldStyle(.roundedBorder)
                .task(id: query) { await search() }
            suggestions
            Toggle(loc("Use current location"), isOn: currentLocation)
                .font(.system(size: 12))
                .toggleStyle(.switch)
                .controlSize(.small)
            PanelSection(title: loc("Your locations")) {
                List {
                    ForEach(store.settings.places) { place in
                        row(place)
                            .keyboardNavigationItem(place.id)
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                    }
                    .onMove(perform: move)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .frame(height: min(CGFloat(store.settings.places.count) * Self.rowHeight, 220))
            }
            Text(loc("Drag to reorder · the first one shows in the menu bar"))
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
        }
    }

    private var currentLocation: Binding<Bool> {
        Binding(
            get: { store.settings.useCurrentLocation },
            set: { value in actions.updateSettings { $0.weather.useCurrentLocation = value } }
        )
    }

    @ViewBuilder
    private var suggestions: some View {
        if searchFailed {
            Text(loc("Search is unavailable right now")).font(.system(size: 11)).foregroundStyle(.secondary)
        }
        KeyboardNavigationRows(results, activate: add) { place in
            Button {
                add(place)
            } label: {
                HStack {
                    Text(place.name).font(.system(size: 12, weight: .semibold))
                    Text(place.country).font(.system(size: 12)).foregroundStyle(.secondary)
                    Spacer()
                    Image(systemName: "plus")
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(store.settings.places.contains { $0.id == place.id })
        }
    }

    private func row(_ place: WeatherPlace) -> some View {
        let report = store.report(for: place)
        return HStack(spacing: 8) {
            Image(systemName: "line.3.horizontal").font(.system(size: 11)).foregroundStyle(.tertiary)
            Button {
                onSelect(place)
            } label: {
                VStack(alignment: .leading, spacing: 1) {
                    Text(place.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text(place.country).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            if let report {
                Image(systemName: report.current.condition.symbol(isDay: report.current.isDay))
                    .foregroundStyle(report.current.condition.tint)
                Text(store.settings.options.degrees(report.current.temperature))
                    .font(.system(size: 13, weight: .medium))
                    .monospacedDigit()
            }
            Button {
                actions.updateSettings { $0.weather.places.removeAll { $0.id == place.id } }
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help(loc("Remove"))
        }
    }

    /// Waits for a pause in typing; a new keystroke cancels this through `task(id:)`.
    private func search() async {
        let text = query.trimmingCharacters(in: .whitespaces)
        searchFailed = false
        guard text.count >= 2 else {
            results = []
            return
        }
        try? await Task.sleep(for: .milliseconds(350))
        guard !Task.isCancelled else { return }
        do {
            results = try await store.search(text)
        } catch {
            results = []
            searchFailed = !Task.isCancelled
        }
    }

    private func add(_ place: WeatherPlace) {
        actions.updateSettings { $0.weather.places.append(place) }
        query = ""
        results = []
    }

    private func move(from source: IndexSet, to destination: Int) {
        actions.updateSettings { $0.weather.places.move(fromOffsets: source, toOffset: destination) }
    }
}
