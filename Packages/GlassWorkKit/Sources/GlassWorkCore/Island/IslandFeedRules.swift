import Foundation

/// The listeners the island runs beyond the monitor's readings. One that serves only muted kinds stays off.
public struct IslandFeedNeeds: Sendable, Equatable {
    /// The default output device: the sound moving to headphones, and the volume following it to a new device.
    public var outputDevice: Bool
    /// Volume and mute listeners on the output device.
    public var soundLevels: Bool
    /// The once-a-second brightness read.
    public var brightness: Bool
    /// Accessory batteries, read when the output moves.
    public var headphoneBatteries: Bool
    /// The Downloads folder watch.
    public var downloads: Bool
    /// The Xcode build poll.
    public var builds: Bool
    /// The Focus files watch.
    public var focus: Bool

    public static let none = IslandFeedNeeds(allowing: IslandMutedKinds(Set(IslandEventKind.allCases)))

    public init(allowing muted: IslandMutedKinds) {
        let levels = muted.allows(.volume)
        let headphones = muted.allows(.airPods)
        outputDevice = levels || headphones
        soundLevels = levels
        brightness = levels
        headphoneBatteries = headphones
        downloads = muted.allows(.downloads)
        builds = muted.allows(.build)
        focus = muted.allows(.focus)
    }
}

/// Rules for what the app hands to the island, kept apart from the listeners so they can be tested.
public enum IslandFeedRules {
    /// How many finished files travel along, so the island can show them as done.
    public static let finishedLimit = 10
    /// The smallest jump between two readings a second apart that counts as the user changing brightness. A
    /// brightness key moves it by 1/16 at once; automatic brightness drifts in much smaller steps, so its slow
    /// changes never show the island.
    public static let brightnessThreshold = 0.05

    /// The Downloads folder as the island wants it: files in progress, and the newest finished ones.
    ///
    /// A browser renames "report.pdf.crdownload" to "report.pdf" when it finishes, so a partial file keeps the path
    /// of its final name; otherwise a finished file could never be matched with its earlier download.
    public static func downloads(from files: [DockFile]) -> [DockFile] {
        let active = files.filter(\.isDownloading).map { file -> DockFile in
            var file = file
            file.path = partialFree(file.path)
            return file
        }
        let activePaths = Set(active.map(\.path))
        let finished = DockFiles.sorted(files.filter { !$0.isDownloading && !activePaths.contains($0.path) })
        return DockFiles.sorted(active) + finished.prefix(finishedLimit)
    }

    /// True when a reading is worth passing on: the first one, one that appears or vanishes, or a jump since the
    /// previous reading (not since the last one shown).
    public static func brightnessChanged(from old: Double?, to new: Double?) -> Bool {
        switch (old, new) {
        case let (old?, new?): abs(old - new) >= brightnessThreshold
        case (nil, nil): false
        default: true
        }
    }

    private static func partialFree(_ path: String) -> String {
        DockFiles.isPartial(name: path) ? (path as NSString).deletingPathExtension : path
    }
}
