import Foundation

/// When to read a stack's folder again for a download that grows: a folder reports files coming and going, not
/// growing.
///
/// A partial file alone says nothing: one left behind by a browser that crashed stays for ever. It counts only
/// while it was written, or changed size, a short while ago.
public struct DockDownloadFollow: Sendable {
    static let freshness: TimeInterval = 120
    static let longestWait = 8

    private struct Seen {
        var size: Int64
        /// Nil until the size is seen to change.
        var grew: Date?
    }

    private var seen: [String: Seen] = [:]
    private var wait = 1

    public init() {}

    /// - Parameter files: Everything in the watched folders.
    /// - Returns: How long to wait before reading again, longer while nothing moves; nil when no download is under
    ///   way.
    public mutating func delay(after files: [DockFile], at now: Date) -> Duration? {
        var next: [String: Seen] = [:]
        var isActive = false
        var isMoving = false
        for file in files where file.isDownloading {
            let before = seen[file.path]
            var entry = Seen(size: file.size, grew: before?.grew)
            if let before, before.size != file.size {
                entry.grew = now
                isMoving = true
            }
            next[file.path] = entry
            let changed = max(file.modified, entry.grew ?? .distantPast)
            if now.timeIntervalSince(changed) < Self.freshness {
                isActive = true
                if before == nil { isMoving = true }
            }
        }
        seen = next
        wait = isMoving || !isActive ? 1 : min(wait * 2, Self.longestWait)
        return isActive ? .seconds(wait) : nil
    }
}
