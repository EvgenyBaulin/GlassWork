import AppKit
@testable import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

/// Russian states that no other suite draws: a weather widget with no city, the island's events and the Hub's edit
/// mode. Pixel snapshots run locally only.
@MainActor
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct NoviceStateSnapshotTests {
    @Test func weatherWithoutACity() {
        var snapshot = WidgetSnapshot(date: sampleNow)
        snapshot.weather = WidgetWeather(hasPlaces: false)
        AppLocalization.$override.withValue(.russian) {
            for size in [WidgetSize.small, .medium] {
                for dark in [true, false] {
                    widgetSnapshot(
                        WidgetFace(kind: .weather, size: size, snapshot: snapshot, now: sampleNow),
                        size: size,
                        dark: dark,
                        named: "no-city-\(size.rawValue)-ru-\(dark ? "dark" : "light")"
                    )
                }
            }
        }
    }

    @Test func islandEvents() {
        AppLocalization.$override.withValue(.russian) {
            for sample in [IslandSample.systemAlert, .meeting] {
                for dark in [true, false] {
                    var island = IslandView(
                        store: IslandSamples.store(sample, expanded: true), geometry: IslandSamples.geometry
                    )
                    island.fixedNow = islandNow
                    let view = ZStack(alignment: .top) {
                        IslandBackdrop(dark: dark)
                        island
                    }
                    .frame(width: 620, height: 200)
                    .environment(\.locale, Locale(identifier: "ru_RU"))
                    .environment(\.timeZone, TimeZone(secondsFromGMT: 3 * 3600)!)
                    .transaction { $0.animation = nil; $0.disablesAnimations = true }
                    snapshotPanel(view, name: "\(sample.rawValue)-ru", dark: dark, testName: "island")
                }
            }
        }
    }

    @Test func hubEditMode() {
        let folder = FileManager.default.temporaryDirectory.appending(path: "GlassWorkNovice-\(UUID().uuidString)")
        let store = SettingsStore(file: SettingsFile(url: folder.appending(path: "settings.json")))
        // Only tiles that read the same on any day and any Mac, as in the English Hub suite.
        store.update { settings in
            for index in settings.modules.indices {
                let id = settings.modules[index].id
                if id == .fans || id == .uptime || id.group == .everyday || id.group == .extra {
                    settings.modules[index].mode = .off
                }
            }
        }
        AppLocalization.$override.withValue(.russian) {
            let view = HubView(monitor: SystemMonitor(), store: store, isEditing: true)
                .environment(\.hardware, .all)
            snapshotPanel(view, name: "edit-ru", dark: false, testName: "hub")
        }
    }
}
