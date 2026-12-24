import Foundation

/// The size of the track and lyric text.
public enum NowPlayingTextSize: String, Codable, CaseIterable, Sendable {
    case small, standard, large

    public var scale: Double {
        switch self {
        case .small: 0.88
        case .standard: 1
        case .large: 1.14
        }
    }
}

/// Which players count and which parts of a track show, on every surface.
///
/// macOS reports one session at a time, so a player filter hides the others rather than switching between them.
public struct NowPlayingOptions: Codable, Sendable, Equatable {
    /// Bundle identifier of the only player to show. Empty means any.
    public var onlyPlayer = ""
    public var excludedPlayers: [String] = []
    public var showsArtwork = true
    public var showsSource = true
    public var showsAlbum = true
    public var showsProgress = true
    /// The time on the right of the bar counts down; off shows the length of the track.
    public var showsRemaining = true
    public var textSize = NowPlayingTextSize.standard
    /// The menu bar item goes away while the player is paused.
    public var hidesPausedItem = false

    public init() {}

    public init(options: [String: String]) {
        onlyPlayer = options["npPlayer"] ?? ""
        excludedPlayers = Self.list(options["npExcluded"])
        showsArtwork = options.flag("npShowArtwork", default: true)
        showsSource = options.flag("npShowSource", default: true)
        showsAlbum = options.flag("npShowAlbum", default: true)
        showsProgress = options.flag("npShowProgress", default: true)
        showsRemaining = options.flag("npShowRemaining", default: true)
        textSize = options.choice("npTextSize", default: .standard)
        hidesPausedItem = options.flag("npHidePaused", default: false)
    }

    public var values: [String: String] {
        [
            "npPlayer": onlyPlayer, "npExcluded": excludedPlayers.joined(separator: ","),
            "npShowArtwork": String(showsArtwork), "npShowSource": String(showsSource),
            "npShowAlbum": String(showsAlbum), "npShowProgress": String(showsProgress),
            "npShowRemaining": String(showsRemaining), "npTextSize": textSize.rawValue,
            "npHidePaused": String(hidesPausedItem),
        ]
    }

    /// Other options of the module stay as they are.
    public static func resetting(_ values: [String: String]) -> [String: String] {
        values.merging(NowPlayingOptions().values) { _, new in new }
    }

    /// The app is matched by its own identifier; a session without one passes unless a single player is asked for.
    public func allows(_ session: NowPlayingSession) -> Bool {
        if !onlyPlayer.isEmpty {
            return session.bundleID == onlyPlayer
        }
        return !(session.bundleID.map(excludedPlayers.contains) ?? false)
    }

    private static func list(_ text: String?) -> [String] {
        (text ?? "").split(separator: ",").map(String.init)
    }

    public init(from decoder: Decoder) throws {
        try self.init(options: decoder.singleValueContainer().decode([String: String].self))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(values)
    }
}
