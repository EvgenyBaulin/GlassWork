import AppKit
@testable import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

@MainActor
struct WidgetSettingsRouteTests {
    @Test func everyRouteLeadsSomewhere() {
        #expect(WidgetKind.weather.featurePageModule == nil)
        #expect(WidgetKind.fans.featurePageModule == nil)
        #expect(WidgetKind.uptime.featurePageModule == .uptime)
        #expect(WidgetKind.github.featurePageModule == nil)
        for kind in WidgetKind.allCases where kind.sharedSettingsModule != nil {
            #expect(SharedDataSettings.modules.contains(kind.sharedSettingsModule ?? .overview))
            #expect(kind.hasWidgetOptions)
        }
    }

    @Test func previewChoicesOnlyForConfigurableWidgets() {
        #expect(WidgetPreviewOptions.applies(to: .digitalClock))
        #expect(WidgetPreviewOptions.applies(to: .endsIn))
        #expect(!WidgetPreviewOptions.applies(to: .nowPlaying))
        #expect(!WidgetPreviewOptions.applies(to: .fans))
    }
}

@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct DockCardSnapshotTests {
    @Test(arguments: [true, false])
    func settings(dark: Bool) {
        recordDockCard(dark: dark, russian: false)
        recordGalleryPreview(dark: dark, russian: false)
    }
}

@MainActor
@Suite(
    .enabled(if: AppLocalization.available.contains("ru")),
    .enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil)
)
struct DockCardRussianSnapshotTests {
    @Test(arguments: [true, false])
    func settings(dark: Bool) {
        recordDockCard(dark: dark, russian: true)
        recordGalleryPreview(dark: dark, russian: true)
    }
}

@MainActor
private func recordDockCard(dark: Bool, russian: Bool) {
    var options = DockCardOptions()
    options.usesSharedSettings = false
    options.timerMinutes = 7
    AppLocalization.$override.withValue(russian ? .russian : .english) {
        snapshotPanel(
            VStack(spacing: 14) {
                DockCardSettingsContent(module: .timers, options: .constant(options), openFeature: {})
                DockCardSettingsContent(module: .generator, options: .constant(DockCardOptions()))
            }.padding(24).frame(width: 680)
                .environment(\.locale, Locale(identifier: russian ? "ru_RU" : "en_US")),
            name: russian ? "card-ru" : "card-en", dark: dark
        )
    }
}

@MainActor
private func recordGalleryPreview(dark: Bool, russian: Bool) {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    var snapshot = WidgetSnapshot(date: now)
    snapshot.everyday.cities = [
        WorldCity(name: "London", timeZone: "Europe/London"),
        WorldCity(name: "Tokyo", timeZone: "Asia/Tokyo"),
    ]
    var selection = WidgetInstanceSelection()
    selection.clockCityIDs = ["Asia/Tokyo"]
    selection.clockShowsLabels = false
    selection.clockFormat = .twentyFourHour
    AppLocalization.$override.withValue(russian ? .russian : .english) {
        snapshotPanel(
            VStack(alignment: .leading) {
                WidgetPreview(
                    kind: .digitalClock,
                    size: .medium,
                    snapshot: selection.project(snapshot, at: now),
                    now: now,
                    style: .selected
                )
                WidgetPreviewOptions(kind: .digitalClock, snapshot: snapshot, selection: .constant(selection))
            }.padding(24).frame(width: 400),
            name: russian ? "preview-ru" : "preview-en", dark: dark
        )
    }
}
