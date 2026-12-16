import Foundation

/// Decides whether a snapshot pushed over XPC may replace the current one.
///
/// Each accepted XPC connection gets a monotonically increasing sequence number (starting at 1).
/// The connection that last adopted a snapshot is the `owner`. A newer connection (a new app process,
/// whose revision counter restarted) resets the baseline; an older one is rejected outright; within the
/// owner connection revisions must not go backwards (an older `blocked = false` must never overwrite a
/// newer `blocked = true`). At boot `owner == 0`, so the first connection is always accepted.
public struct SnapshotOrdering: Sendable {
    public enum Verdict: Equatable, Sendable {
        case adopt
        /// Same connection, lower revision: acknowledged but not adopted.
        case ignoreStale
        /// The sender is older than the owner connection.
        case rejectOldConnection
    }

    public private(set) var owner: UInt64 = 0
    public private(set) var revision: Int?

    public init() {}

    public mutating func evaluate(revision: Int, connection: UInt64) -> Verdict {
        if connection < owner {
            return .rejectOldConnection
        }
        if connection == owner, let current = self.revision, revision < current {
            return .ignoreStale
        }
        owner = connection
        self.revision = revision
        return .adopt
    }

    /// A connection whose snapshot could not be read takes ownership without a revision, so an older
    /// connection cannot replace the fail-closed state. Returns false for a sender older than the owner.
    public mutating func claim(connection: UInt64) -> Bool {
        guard connection >= owner else { return false }
        owner = connection
        revision = nil
        return true
    }
}
