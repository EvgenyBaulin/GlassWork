import AppKit
import Foundation
@testable import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

/// The Photo Frame widget of the Dock: its tile and card with photos, and both without.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct DockPhotoFrameSnapshotTests {
    /// 12 Aug 2025: a fixed moment, so the rotation always lands on the same photo.
    private let now = Date(timeIntervalSince1970: 1_754_999_100)

    /// A made-up picture: sky above, a darker band of ground below, so cropping and fitting show.
    private static let picture: Data = {
        let image = NSImage(size: NSSize(width: 400, height: 260), flipped: false) { rect in
            NSColor(red: 0.43, green: 0.78, blue: 0.88, alpha: 1).setFill()
            rect.fill()
            NSColor(red: 0.18, green: 0.23, blue: 0.55, alpha: 1).setFill()
            NSRect(x: 0, y: 0, width: rect.width, height: rect.height * 0.35).fill()
            NSColor(red: 0.96, green: 0.78, blue: 0.26, alpha: 1).setFill()
            NSBezierPath(ovalIn: NSRect(x: 280, y: 160, width: 50, height: 50)).fill()
            return true
        }
        let bitmap = image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))
        return bitmap?.representation(using: .png, properties: [:]) ?? Data()
    }()

    private var ready: PhotoFrameData {
        var data = PhotoFrameData()
        data.state = .ready
        data.folderName = "Lake trip"
        data.total = 6
        data.photos = (0 ..< 6).map { WidgetPhoto(id: "photoFrame-\($0)", date: now, name: "IMG_\($0).jpg") }
        return data
    }

    private func card(_ data: PhotoFrameData) -> some View {
        DockPhotoFrameCardContent(data: data, now: now, image: { _ in Self.picture })
            .environment(\.locale, Locale(identifier: "en_GB"))
    }

    private func tile(_ thumbnail: Data?) -> some View {
        DockPhotoTileFace(thumbnail: thumbnail, size: 56)
            .frame(width: 56, height: 56)
            .background(.black.opacity(0.28), in: .rect(cornerRadius: 56 / 4.5))
            .padding(8)
    }

    @Test(arguments: [true, false])
    func photo(dark: Bool) {
        assertPanel(card(ready), width: 320, height: 236, dark: dark, name: "dock-photo-frame-card")
    }

    @Test(arguments: [true, false])
    func noFolder(dark: Bool) {
        assertPanel(card(PhotoFrameData()), width: 320, height: 170, dark: dark, name: "dock-photo-frame-empty")
    }

    @Test
    func emptyFolder() {
        var data = ready
        data.photos = []
        assertPanel(card(data), width: 320, height: 170, dark: true, name: "dock-photo-frame-empty-folder")
    }

    @Test(arguments: [true, false])
    func tiles(dark: Bool) {
        assertPanel(tile(Self.picture), width: 72, height: 72, dark: dark, name: "dock-photo-frame-tile")
        assertPanel(tile(nil), width: 72, height: 72, dark: dark, name: "dock-photo-frame-tile-empty")
    }
}

struct DockPhotoFrameTests {
    @Test
    func theDockPhotoFrameReadsTheWidgetsPhotos() {
        #expect(WidgetKind.inDock([.photoFrame, .timers]) == [.photoFrame])
        #expect(WidgetKind.inDock([.timers]).isEmpty)
        #expect(ModuleID.photoFrame.isDockOnly)
        #expect(ModuleID.dockWidgets.contains(.photoFrame))
    }
}
