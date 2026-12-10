import Foundation

/// Flows held while a fresh country check is pending. Insertion-ordered.
public struct PausedFlows<ID: Hashable & Sendable>: Sendable {
    private var entries: [(id: ID, addedAt: Date)] = []

    public init() {}

    public var isEmpty: Bool {
        entries.isEmpty
    }

    public var count: Int {
        entries.count
    }

    public mutating func add(_ id: ID, at addedAt: Date) {
        entries.append((id, addedAt))
    }

    public mutating func drainAll() -> [ID] {
        defer { entries.removeAll() }
        return entries.map(\.id)
    }

    /// Removes and returns entries with `now - addedAt > timeout`. A negative age (wall clock moved
    /// backwards) counts as older than any timeout, so such entries never get stuck.
    public mutating func expired(now: Date, timeout: Duration = .seconds(5)) -> [ID] {
        let components = timeout.components
        let limit = TimeInterval(components.seconds) + TimeInterval(components.attoseconds) / 1e18
        var out: [ID] = []
        var kept: [(id: ID, addedAt: Date)] = []
        for entry in entries {
            let age = now.timeIntervalSince(entry.addedAt)
            if age < 0 || age > limit {
                out.append(entry.id)
            } else {
                kept.append(entry)
            }
        }
        entries = kept
        return out
    }

    /// Removes and returns entries with `now - addedAt >= grace`, in insertion order. A negative age
    /// counts as older than any threshold.
    /// Used to skip flows paused so recently that the system may not have received `.pause()` yet.
    public mutating func drain(olderThan grace: TimeInterval, now: Date) -> [ID] {
        var out: [ID] = []
        var kept: [(id: ID, addedAt: Date)] = []
        for entry in entries {
            let age = now.timeIntervalSince(entry.addedAt)
            if age < 0 || age >= grace {
                out.append(entry.id)
            } else {
                kept.append(entry)
            }
        }
        entries = kept
        return out
    }
}
