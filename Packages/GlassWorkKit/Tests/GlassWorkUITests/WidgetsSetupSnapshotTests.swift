import AppKit
@testable import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

/// Pixel snapshots depend on the exact macOS and Xcode version, so they run locally only.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct WidgetsSetupSnapshotTests {
    private let locale = Locale(identifier: "en_US")
    private let timeZone = TimeZone.gmt
    /// 2 November 2026, 09:41 in the fixture's time zone.
    private let now = sampleNow
    private let allSix: [WidgetKind] = [.weather, .activity, .git, .upNext, .nowPlaying, .rates]
    private let firstFour: [WidgetKind] = [.weather, .activity, .git, .upNext]

    private func store() -> SettingsStore {
        let folder = FileManager.default.temporaryDirectory.appending(path: "GlassWorkWidgets-\(UUID().uuidString)")
        let store = SettingsStore(file: SettingsFile(url: folder.appending(path: "settings.json")))
        store.update { settings in
            settings = AppSettings()
            settings.weather.useCurrentLocation = true
            settings.weather.refreshMinutes = 30
            settings.update(.sensors) { $0.options[ItemOption.temperatureUnit] = TemperatureUnit.celsius.rawValue }
        }
        return store
    }

    private var sample: WidgetSnapshot {
        var snapshot = WidgetSnapshot(date: now)
        snapshot.temperatureUnit = .celsius
        snapshot.cpu = CPUSample(total: 0.23, user: 0.15, system: 0.08, idle: 0.77, cores: [0.3, 0.2])
        snapshot.memory = VMCounters(
            pageSize: 16384, free: 100_000, wired: 200_000, compressor: 100_000,
            purgeable: 1000, external: 200_000, internal: 900_000
        ).sample(total: 36_000_000_000, swapUsed: 1_200_000_000, swapTotal: 2_000_000_000, pressure: .normal)
        snapshot.gpu = GPUSample(name: "Apple M3 Pro", device: 0.08, renderer: 0.15, tiler: 0.12, memoryInUse: 0)
        snapshot.place = WeatherPlace(id: 1, name: "Moscow", country: "Russia", latitude: 55.75, longitude: 37.62)
        snapshot.weather = DataSamples.weather.weather
        snapshot.rates = DataSamples.rates.rates
        snapshot.git = DataSamples.git.git
        snapshot.events = [
            AgendaEvent(
                id: "1", title: "Yoga",
                start: now.addingTimeInterval(7740), end: now.addingTimeInterval(11340)
            ),
        ]
        var session = NowPlayingSession(
            track: NowPlayingTrack(
                title: "Northern Lights", artist: "Paper Satellites", album: "Static Bloom", duration: 240
            ),
            isPlaying: true,
            elapsed: 168,
            elapsedAt: now
        )
        session.appName = "Music"
        snapshot.nowPlaying = NowPlayingWidgetData(session: session)
        return snapshot
    }

    /// The window's content area at the sizes of the design (632 wide, 568 high).
    private func harness(kinds: [WidgetKind], selection: WidgetKind?, dark: Bool, width: CGFloat = 680) -> some View {
        WidgetsSetupSection(
            store: store(),
            kinds: kinds,
            snapshot: { sample },
            now: now,
            desktopCounts: [.weather: 1],
            selection: selection,
            sizes: [.rates: .medium, .weather: selection == nil ? .small : .medium]
        ) {
            EmptyView()
        }
        .frame(width: width, height: 568 + 28, alignment: .top)
        .background(
            dark
                ? Color(red: 0x24 / 255, green: 0x20 / 255, blue: 0x32 / 255)
                : Color(red: 241 / 255, green: 240 / 255, blue: 245 / 255)
        )
        .environment(\.hardware, .all)
        .environment(\.locale, locale)
        .environment(\.timeZone, timeZone)
    }

    @Test(arguments: [true, false])
    func gallery(dark: Bool) {
        snapshotPanel(harness(kinds: allSix, selection: nil, dark: dark), name: "gallery", dark: dark)
    }

    @Test(arguments: [true, false])
    func weatherSelected(dark: Bool) {
        snapshotPanel(harness(kinds: firstFour, selection: .weather, dark: dark), name: "weather-selected", dark: dark)
    }

    @Test(arguments: [true, false], [false, true])
    func minimumWidth(dark: Bool, selected: Bool) {
        snapshotPanel(
            harness(kinds: firstFour, selection: selected ? .weather : nil, dark: dark, width: 532),
            name: selected ? "minimum-selected" : "minimum-gallery", dark: dark
        )
    }

    @Test(arguments: [true, false])
    func wideSelection(dark: Bool) {
        snapshotPanel(
            harness(kinds: firstFour, selection: .weather, dark: dark, width: 900),
            name: "wide-selected",
            dark: dark
        )
    }
}
