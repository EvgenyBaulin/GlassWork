import Foundation

/// The words the sample data of the widget gallery is written with, in the app's language.
public struct WidgetSampleWords: Sendable {
    public var city: String
    public var event: String
    public var reminder: String
    public var song: String
    public var artist: String

    public init(city: String, event: String, reminder: String, song: String, artist: String) {
        self.city = city
        self.event = event
        self.reminder = reminder
        self.song = song
        self.artist = artist
    }
}

public extension WidgetSnapshot {
    /// The same snapshot with made-up figures where it has none, so a preview in the gallery shows what a widget
    /// looks like instead of "Checking…" or 0%. Only the gallery uses it; real widgets never see these figures.
    func filledForGallery(now: Date, words: WidgetSampleWords) -> WidgetSnapshot {
        var result = self
        result.fillSystem()
        result.fillWeatherAndRates(now: now, city: words.city)
        result.fillDay(now: now, words: words)
        return result
    }

    private mutating func fillSystem() {
        if cpu == nil {
            cpu = CPUSample(total: 0.23, user: 0.15, system: 0.08, idle: 0.77, cores: [0.3, 0.2, 0.25, 0.17])
        }
        if memory == nil {
            memory = VMCounters(
                pageSize: 16384, free: 100_000, wired: 200_000, compressor: 100_000,
                purgeable: 1000, external: 200_000, internal: 900_000
            ).sample(total: 36_000_000_000, swapUsed: 1_200_000_000, swapTotal: 2_000_000_000, pressure: .normal)
        }
        if gpu == nil {
            gpu = GPUSample(name: "Apple", device: 0.12, renderer: 0.15, tiler: 0.1, memoryInUse: 0)
        }
    }

    private mutating func fillWeatherAndRates(now: Date, city: String) {
        if weather?.reports.isEmpty != false {
            let conditions: [WeatherCondition] = [.partlyCloudy, .cloudy, .rain, .cloudy, .clear, .clear]
            let report = WeatherReport(
                place: WeatherPlace(id: 0, name: city, country: "", latitude: 0, longitude: 0),
                timeZone: TimeZone.current.identifier,
                fetchedAt: now,
                current: CurrentWeather(
                    temperature: 12, feelsLike: 10, humidity: 64, windSpeed: 4, uvIndex: 3,
                    condition: .partlyCloudy, isDay: true
                ),
                hours: (0 ..< 12).map { index in
                    HourForecast(
                        date: now.addingTimeInterval(Double(index) * 3600),
                        temperature: 12 + Double(index % 3),
                        condition: conditions[index % conditions.count],
                        isDay: true
                    )
                },
                days: (0 ..< 7).map { index in
                    DayForecast(
                        date: now.addingTimeInterval(Double(index) * 86400),
                        low: 6 + Double(index % 3),
                        high: 14 - Double(index % 4),
                        condition: conditions[index % conditions.count]
                    )
                }
            )
            weather = WidgetWeather(reports: [report])
        }
        if rates?.quotes.isEmpty != false {
            let values = [80.1, 80.6, 80.3, 81.0, 80.8, 81.2, 81.4]
            let history = values.enumerated().map { index, value in
                RatePoint(date: now.addingTimeInterval(Double(index - values.count) * 86400), value: value)
            }
            let quote = RateQuote(
                pair: RatePair(base: "USD", quote: "RUB"), source: .cbr, value: 81.4, change: 0.2,
                history: history, date: now
            )
            rates = WidgetRates(quotes: [quote], updatedAt: now)
        }
    }

    private mutating func fillDay(now: Date, words: WidgetSampleWords) {
        if git?.repositories.isEmpty != false {
            var status = GitStatus()
            status.branch = "main"
            status.changed = 3
            status.ahead = 2
            git = .repositories([
                GitRepository(path: "/project", status: status, lastCommit: now.addingTimeInterval(-7200)),
            ])
        }
        if events.isEmpty {
            events = [AgendaEvent(
                id: "gallery", title: words.event,
                start: now.addingTimeInterval(5400), end: now.addingTimeInterval(9000)
            )]
            outlook = nil
            eventsAccess = .granted
        }
        if todos.isEmpty {
            todos = [TodoItem(id: "gallery", title: words.reminder, listName: words.reminder, due: now)]
            todoSummary = nil
            remindersAccess = .granted
        }
        if nowPlaying == nil {
            var session = NowPlayingSession(
                track: NowPlayingTrack(title: words.song, artist: words.artist, album: nil, duration: 240),
                isPlaying: true,
                elapsed: 90,
                elapsedAt: now
            )
            session.appName = nil
            nowPlaying = NowPlayingWidgetData(session: session)
        }
    }
}
