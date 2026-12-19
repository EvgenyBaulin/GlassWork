import AppKit
import GlassWorkCore
import ScreenCaptureKit

/// Takes pictures of menu bar items as the menu bar draws them. Needs Screen Recording, and the items on screen.
///
/// An item's own window gives a picture without the wallpaper behind it. On macOS 27 the menu bar draws items
/// itself and there may be no such window; then the item's place on the screen is captured instead.
@MainActor
enum MenuBarPictures {
    static var isAllowed: Bool {
        CGPreflightScreenCaptureAccess()
    }

    static func take(_ items: [HiddenBarItem]) async -> [String: NSImage] {
        let placed = items.filter { $0.entry.isOnScreen && $0.entry.height > 0 }
        guard isAllowed, !placed.isEmpty else { return [:] }
        let windows = await (try? SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true))?
            .windows ?? []
        var pictures: [String: NSImage] = [:]
        for item in placed {
            let frame = item.entry.frame
            let own = windows.first { window in
                window.owningApplication?.processID == item.entry.pid && window.frame.insetBy(dx: -2, dy: -2)
                    .contains(frame) && window.frame.width <= frame.width + 4
            }
            let image = if let own {
                await capture(own, size: frame.size)
            } else {
                try? await SCScreenshotManager.captureImage(in: frame)
            }
            if let image {
                pictures[item.pictureKey] = NSImage(cgImage: image, size: frame.size)
            }
        }
        return pictures
    }

    private static func capture(_ window: SCWindow, size: CGSize) async -> CGImage? {
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let configuration = SCStreamConfiguration()
        let scale = CGFloat(filter.pointPixelScale)
        configuration.width = Int(size.width * scale)
        configuration.height = Int(size.height * scale)
        configuration.showsCursor = false
        configuration.ignoreShadowsSingleWindow = true
        return try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
    }
}
