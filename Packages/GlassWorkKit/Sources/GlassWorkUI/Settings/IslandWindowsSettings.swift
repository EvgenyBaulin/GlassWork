import GlassWorkCore
import SwiftUI

/// What the Island page needs to offer Window Tiles. The switches are the ones of the Window Tiles page.
public struct IslandWindowsControls {
    let tiles: Binding<WindowTilesSettings>
    let isTrusted: Bool
    let openShortcuts: () -> Void
    let openAccessibilitySettings: () -> Void

    public init(
        tiles: Binding<WindowTilesSettings>, isTrusted: Bool,
        openShortcuts: @escaping () -> Void, openAccessibilitySettings: @escaping () -> Void
    ) {
        self.tiles = tiles
        self.isTrusted = isTrusted
        self.openShortcuts = openShortcuts
        self.openAccessibilitySettings = openAccessibilitySettings
    }
}

/// Arranging windows, set up beside the island they are dragged to.
struct IslandWindowsSettings: View {
    let controls: IslandWindowsControls
    let islandIsOn: Bool

    private var tiles: WindowTilesSettings { controls.tiles.wrappedValue }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if tiles.isEnabled, !controls.isTrusted {
                PanelBanner(
                    symbol: "lock.shield",
                    title: loc("GlassWork needs Accessibility"),
                    message: loc("""
                    Turn on GlassWork in Privacy & Security → Accessibility. \
                    If it is not in the list, press + and add it from Applications.
                    """),
                    actionTitle: loc("Open System Settings"),
                    action: controls.openAccessibilitySettings
                )
            }
            SettingsGroup(loc("Windows")) {
                SettingsToggleRow(
                    loc("Use Window Tiles"),
                    caption: loc("Puts a window where you want it — by shortcut or by dragging it to the island."),
                    isOn: controls.tiles.isEnabled, systemImage: "rectangle.split.2x2"
                )
                SettingsDivider()
                SettingsToggleRow(
                    loc("Drag windows to the island"),
                    caption: dragCaption,
                    isOn: Binding(
                        get: { tiles.offersDragToIsland && islandIsOn },
                        set: { controls.tiles.wrappedValue.dragsToIsland = $0 }
                    ), systemImage: "hand.draw"
                )
                .disabled(!tiles.isEnabled || !islandIsOn)
                SettingsDivider()
                SettingsToggleRow(
                    loc("Show a short preview"),
                    caption: loc("""
                    A short preview shows where the window goes. Turning it off moves the window straight away.
                    """),
                    isOn: controls.tiles.showsPreview, systemImage: "eye"
                )
                .disabled(!tiles.isEnabled)
                SettingsDivider()
                SettingsRow(loc("Keyboard shortcuts"), systemImage: "keyboard") {
                    SettingsButton(loc("Open"), action: controls.openShortcuts)
                }
            }
        }
    }

    private var dragCaption: String {
        if !islandIsOn { return loc("Turn on the Island to use this") }
        if !tiles.isEnabled { return loc("Turn on Window Tiles to use this") }
        return loc("Drag a window by its title bar to the top middle of the screen and drop it on a layout")
    }
}
