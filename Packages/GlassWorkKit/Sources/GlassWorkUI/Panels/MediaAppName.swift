import GlassWorkCore

/// Names of Apple's own players in the app's language: macOS gives them in the system's one.
enum MediaAppName {
    static func localized(bundleID: String?, fallback: String) -> String {
        switch bundleID {
        case "com.apple.Music": loc("Music")
        case "com.apple.podcasts": loc("Podcasts")
        default: fallback
        }
    }
}

extension NowPlayingSession {
    /// `sourceName` as it is shown on screen.
    var shownSourceName: String? {
        sourceName.map { MediaAppName.localized(bundleID: bundleID, fallback: $0) }
    }
}
