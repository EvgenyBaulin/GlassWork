import Foundation

/// Finder already handles its special destinations (Recents, Computer, iCloud) when reopened.
public enum DockFinderClick: Equatable, Sendable {
    case activate
    case openFolder(URL)
    case reopen

    public static func resolve(
        hasWindows: Bool,
        newWindowTarget: String?,
        newWindowTargetPath: String?
    ) -> DockFinderClick {
        guard !hasWindows else { return .activate }
        if newWindowTarget == "PfLo", let path = newWindowTargetPath,
           let url = URL(string: path), url.isFileURL, url.host == nil || url.host == "localhost",
           url.path.hasPrefix("/")
        {
            return .openFolder(url.standardizedFileURL)
        }
        // Missing, special or unreadable preferences remain Finder's decision; never choose a fallback folder.
        return .reopen
    }
}
