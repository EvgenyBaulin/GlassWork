import AppKit
@testable import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

/// The Island settings page, unscrolled so every group shows.
/// Pixel snapshots depend on the exact macOS and Xcode version, so they run locally only.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct IslandSettingsSnapshotTests {
    @Test(arguments: [true, false])
    func island(dark: Bool) {
        var settings = IslandSettings()
        settings.mutedEvents = IslandMutedKinds([.volume, .copied, .devServers])
        settings.eventDuration = .long
        settings.miniWidgets = IslandMiniSet(ids: ["cpu", "upNext"])
        AppLocalization.$override.withValue(.english) {
            snapshotPanel(islandSettingsPage(settings), name: "island", dark: dark)
        }
    }

    @Test(arguments: [true, false])
    func islandOffWithoutShelf(dark: Bool) {
        var settings = IslandSettings()
        settings.isEnabled = false
        AppLocalization.$override.withValue(.english) {
            snapshotPanel(islandSettingsPage(settings, shelfIsOn: false), name: "island-off", dark: dark)
        }
    }

    @Test(arguments: [IslandOpenMode.hover, .hoverOrClick], [true, false])
    func hoverOpening(mode: IslandOpenMode, dark: Bool) {
        var settings = IslandSettings()
        settings.openMode = mode
        settings.automaticallyExpands = true
        settings.hoverDelay = 0.65
        settings.meetingLeadMinutes = 15
        AppLocalization.$override.withValue(.english) {
            snapshotPanel(islandSettingsPage(settings), name: mode.rawValue, dark: dark)
        }
    }

    @Test(arguments: [true, false])
    func advancedAndUnavailableSources(dark: Bool) {
        var settings = IslandSettings()
        settings.calendarIDs = ["missing"]
        settings.weatherPlaceID = 999
        settings.quietInFullScreen = true
        AppLocalization.$override.withValue(.english) {
            snapshotPanel(islandSettingsPage(settings, advanced: true), name: "advanced", dark: dark)
        }
    }
}

@MainActor
@Suite(
    .enabled(if: AppLocalization.available.contains("ru")),
    .enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil)
)
struct IslandSettingsRussianSnapshotTests {
    @Test(arguments: IslandOpenMode.allCases, [true, false])
    func island(mode: IslandOpenMode, dark: Bool) {
        var settings = IslandSettings()
        settings.openMode = mode
        settings.automaticallyExpands = true
        settings.meetingLeadMinutes = 15
        AppLocalization.$override.withValue(.russian) {
            snapshotPanel(
                islandSettingsPage(settings, advanced: mode == .hoverOrClick, russian: true),
                name: "island-ru-" + mode.rawValue, dark: dark
            )
        }
    }
}

@MainActor
private func islandSettingsPage(
    _ settings: IslandSettings, shelfIsOn: Bool = true, advanced: Bool = false, russian: Bool = false
) -> some View {
    IslandSettingsContent(
        settings: .constant(settings), shelfIsOn: shelfIsOn,
        showsAdvanced: advanced, showsCompactChoices: advanced
    )
    .padding(.horizontal, 24)
    .padding(.vertical, 16)
    .frame(width: 680, alignment: .top)
    .background {
        ZStack {
            SetupWallpaper(angle: 135.80693)
            MainChrome.windowFill
        }
    }
    .environment(\.locale, Locale(identifier: russian ? "ru_RU" : "en_US"))
}

@MainActor
struct IslandSettingsRouteTests {
    @Test(arguments: [
        "Open the island", "Открывать остров", "Hover delay", "время автораскрытия",
        "mini widgets", "приоритет", "пример события", "компактном острове",
    ])
    func newControlsCanBeFoundInEitherLanguage(query: String) {
        let results = SettingsIndex.search(query)
        #expect(results.contains { $0.result.destination == .island })
    }
}
