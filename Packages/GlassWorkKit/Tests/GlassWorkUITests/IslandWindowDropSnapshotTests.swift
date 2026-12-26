import Foundation
@testable import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

/// The island's window card and the Windows section of its settings page.
@MainActor
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct IslandWindowDropSnapshotTests {
    private static let geometry = IslandGeometry(screen: IslandScreen(
        frame: CGRect(x: 0, y: 0, width: 1512, height: 982), safeAreaTop: 32,
        auxiliaryLeftWidth: 663.5, auxiliaryRightWidth: 663.5, menuBarHeight: 32
    ))

    @Test(arguments: [AppLanguage.russian, .english])
    func windowCard(language: AppLanguage) {
        AppLocalization.$override.withValue(language) {
            for highlighted in [nil, TileLayout.rightHalf] {
                let store = IslandStore()
                store.showWindowDrop(highlighting: highlighted)
                var island = IslandView(store: store, geometry: Self.geometry)
                island.fixedNow = islandNow
                let view = ZStack(alignment: .top) {
                    IslandBackdrop(dark: true)
                    island
                }
                .frame(width: 620, height: 340)
                .transaction { $0.animation = nil; $0.disablesAnimations = true }
                let name = highlighted == nil ? "card" : "card-highlighted"
                snapshotPanel(
                    view, name: "\(name)-\(language == .russian ? "ru" : "en")", testName: "windowDrop"
                )
            }
        }
    }

    @Test func theSurfaceCoversTheWholeGrid() {
        let store = IslandStore()
        store.showWindowDrop(highlighting: nil)
        let view = IslandView(store: store, geometry: Self.geometry)
        let frame = view.surfaceFrame(now: islandNow)
        #expect(frame.size == TileDropGrid.cardSize(notchHeight: 32))
        #expect(frame.maxY == Self.geometry.notch.maxY)
        for layout in TileLayout.allCases {
            let cell = TileDropGrid.cell(layout, card: frame, notchHeight: 32)
            #expect(view.contains(CGPoint(x: cell.midX, y: cell.midY), in: frame))
        }
        store.endWindowDrop()
        #expect(view.surfaceFrame(now: islandNow) == Self.geometry.notch)
    }

    @Test(arguments: [AppLanguage.russian, .english], [true, false])
    func windowsSettings(language: AppLanguage, dark: Bool) {
        AppLocalization.$override.withValue(language) {
            var tiles = WindowTilesSettings()
            tiles.isEnabled = true
            let suffix = language == .russian ? "ru" : "en"
            snapshotPanel(
                section(tiles, trusted: true, islandIsOn: true, language: language),
                name: "settings-\(suffix)", dark: dark, testName: "windowDrop"
            )
            snapshotPanel(
                section(tiles, trusted: false, islandIsOn: false, language: language),
                name: "settings-island-off-no-access-\(suffix)", dark: dark, testName: "windowDrop"
            )
        }
    }

    private func section(
        _ tiles: WindowTilesSettings, trusted: Bool, islandIsOn: Bool, language: AppLanguage
    ) -> some View {
        IslandWindowsSettings(
            controls: IslandWindowsControls(
                tiles: .constant(tiles), isTrusted: trusted, openShortcuts: {}, openAccessibilitySettings: {}
            ),
            islandIsOn: islandIsOn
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
        .environment(\.locale, Locale(identifier: language == .russian ? "ru_RU" : "en_US"))
    }
}
