import AppKit
import GlassWorkCore

@MainActor
enum IslandInterruption {
    static func isQuiet(_ settings: IslandSettings) -> Bool {
        guard let app = NSWorkspace.shared.frontmostApplication else { return false }
        if let id = app.bundleIdentifier, settings.quietApps.contains(id) { return true }
        guard settings.quietInFullScreen, let primary = NSScreen.screens.first else { return false }
        let screens = NSScreen.screens.map {
            ScreenSpace.flipped($0.frame, primaryHeight: primary.frame.height)
        }
        let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
        return (info as? [[String: Any]] ?? []).contains { entry in
            guard entry[kCGWindowOwnerPID as String] as? Int32 == app.processIdentifier,
                  entry[kCGWindowLayer as String] as? Int == 0,
                  let bounds = entry[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds)
            else { return false }
            return screens.contains { screen in
                abs(rect.minX - screen.minX) <= 1 && abs(rect.minY - screen.minY) <= 1
                    && rect.width >= screen.width - 1 && rect.height >= screen.height - 1
            }
        }
    }
}
