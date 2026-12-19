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
    private func page(_ settings: IslandSettings, shelfIsOn: Bool, dark: Bool) -> some View {
        IslandSettingsContent(settings: .constant(settings), shelfIsOn: shelfIsOn)
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
            .frame(width: 680, alignment: .top)
            .background {
                ZStack {
                    SetupWallpaper(angle: 135.80693)
                    MainChrome.windowFill
                }
            }
            .environment(\.locale, Locale(identifier: "en_US"))
            .environment(\.colorScheme, dark ? .dark : .light)
    }

    @Test(arguments: [true, false])
    func island(dark: Bool) {
        var settings = IslandSettings()
        settings.mutedEvents = IslandMutedKinds([.volume, .copied, .devServers])
        settings.eventDuration = .long
        settings.miniWidgets = IslandMiniSet(ids: ["cpu", "upNext"])
        snapshotPanel(page(settings, shelfIsOn: true, dark: dark), name: "island", dark: dark)
    }

    @Test(arguments: [true, false])
    func islandOffWithoutShelf(dark: Bool) {
        var settings = IslandSettings()
        settings.isEnabled = false
        snapshotPanel(page(settings, shelfIsOn: false, dark: dark), name: "island-off", dark: dark)
    }
}
