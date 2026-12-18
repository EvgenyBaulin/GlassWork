import Foundation
@testable import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

/// The Mirror widget of the Dock: the card with the design's stand-in picture (the camera cannot run in a test), the
/// card asking for access, and the tiles.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct DockMirrorSnapshotTests {
    private func tile(_ access: CameraMirror.Access, isOn: Bool) -> some View {
        DockMirrorTileFace(access: access, isOn: isOn, size: 56)
            .frame(width: 56, height: 56)
            .background(.black.opacity(0.28), in: .rect(cornerRadius: 56 / 4.5))
            .padding(8)
    }

    @Test(arguments: [true, false])
    func cameraOn(dark: Bool) {
        assertPanel(
            DockMirrorCardContent(access: .allowed),
            width: 320,
            height: 250,
            dark: dark,
            name: "dock-mirror-card"
        )
    }

    @Test(arguments: [true, false])
    func needsAccess(dark: Bool) {
        assertPanel(
            DockMirrorCardContent(access: .notAsked), width: 320, height: 170, dark: dark, name: "dock-mirror-access"
        )
    }

    @Test(arguments: [true, false])
    func tiles(dark: Bool) {
        assertPanel(tile(.allowed, isOn: true), width: 72, height: 72, dark: dark, name: "dock-mirror-tile-on")
        assertPanel(tile(.allowed, isOn: false), width: 72, height: 72, dark: dark, name: "dock-mirror-tile")
        assertPanel(tile(.denied, isOn: false), width: 72, height: 72, dark: dark, name: "dock-mirror-tile-denied")
    }
}

struct DockMirrorTests {
    @Test
    func theMirrorIsADockWidgetThatCanBeAddedAndRemoved() {
        #expect(ModuleID.mirror.isDockOnly)
        #expect(ModuleID.dockWidgets.contains(.mirror))
        #expect(ModuleID.mirror.hasDockCard)
    }
}
