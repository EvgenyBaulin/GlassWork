import Foundation

/// What the network path looks like; a change of any part is a network change.
public struct PathSignature: Equatable, Sendable {
    public var satisfied: Bool
    public var interfaces: [String]
    public var gateways: [String]
    public var ipv4: Bool
    public var ipv6: Bool

    public init(satisfied: Bool, interfaces: [String], gateways: [String], ipv4: Bool, ipv6: Bool) {
        self.satisfied = satisfied
        self.interfaces = interfaces
        self.gateways = gateways
        self.ipv4 = ipv4
        self.ipv6 = ipv6
    }
}

/// The filter's policy state without NetworkExtension types: the snapshot in force, which connection it
/// came from, app liveness and the last network change. The extension keeps one under its lock.
public struct FilterCore: Sendable {
    /// Where the snapshot in force at boot came from.
    public enum Boot: Equatable, Sendable {
        case stored
        /// Protection was configured but the stored snapshot is missing or unreadable.
        case closed
        /// Protection was never configured.
        case unconfigured
    }

    public enum ApplyResult: Equatable, Sendable {
        case adopted
        /// Lower revision on the owner connection: acknowledged, not adopted.
        case ignoredStale
        case rejectedOldConnection
        /// Could not be read: the filter switched to the closed snapshot.
        case undecodable
    }

    /// What to write to storage after `apply`.
    public enum Persist: Equatable, Sendable {
        /// Store the snapshot and the "protection configured" marker.
        case store(Data, configured: Bool)
        /// Remove the stored snapshot but keep "configured", so a restart boots closed.
        case clearSnapshot
    }

    public private(set) var decider: FlowDecider
    public let boot: Boot
    /// The last pause started, to be stored by the caller whenever it changes.
    public private(set) var pause: PauseRecord?
    private let clock: PauseClock
    /// Connection whose snapshot is in force; nil for the boot snapshot or the closed fallback. Only its
    /// heartbeats count as the app being present.
    public private(set) var acceptedConnection: UInt64?
    public private(set) var appLastSeen: Date?
    public private(set) var pathChangedAt: Date?
    /// Bumped whenever the decider changes; cached flow classes of an older generation are stale.
    public private(set) var generation: UInt64 = 0

    private var ordering = SnapshotOrdering()
    /// Whether the last `enterStrictPause` saw traffic paused in allow-only mode.
    private var strictPauseActive = false
    private var path: PathSignature?

    public var snapshot: GuardSnapshot {
        decider.snapshot
    }

    /// `configured` is the stored marker; nil (written by no version yet) counts as configured when a
    /// snapshot was stored, since snapshots are only stored once the app has run protection.
    public init(
        stored: Data?,
        configured: Bool?,
        pause: PauseRecord? = nil,
        now: Date = Date(),
        clock: PauseClock = .system
    ) {
        self.pause = pause
        self.clock = clock
        let decoded = stored.flatMap { try? JSONDecoder().decode(GuardSnapshot.self, from: $0) }
        let wasConfigured = configured ?? (stored != nil)
        if let decoded {
            decider = FlowDecider(snapshot: decoded)
            boot = .stored
        } else if wasConfigured {
            decider = FlowDecider(snapshot: .closed)
            boot = .closed
        } else {
            decider = FlowDecider(snapshot: .unconfigured)
            boot = .unconfigured
        }
        // A stored snapshot alone never pauses: only the record of a pause this filter started does.
        decider.suspended = pauseRuns(until: decider.snapshot.pausedUntil, now: now)
    }

    /// Whether the recorded pause ending at `until` still runs; marks it ended once it does not.
    private mutating func pauseRuns(until: Date?, now: Date) -> Bool {
        guard let until, let record = pause, record.belongs(to: until) else { return false }
        guard record.isOver(now: now, clock: clock) else { return true }
        pause?.ended = true
        return false
    }

    /// The pause of an adopted snapshot: a new end is recorded with the duration still ahead, a known one
    /// keeps its monotonic deadline, however the wall clock has moved since.
    private mutating func startPause(until: Date?, now: Date) -> Bool {
        guard let until else { return false }
        if pause?.belongs(to: until) != true {
            pause = PauseRecord(
                until: until, boot: clock.boot,
                deadline: clock.uptime() + max(0, until.timeIntervalSince(now)), ended: false
            )
        }
        return pauseRuns(until: until, now: now)
    }

    /// Decodes a snapshot and compiles its rules. Kept apart from `apply` so the caller can do this
    /// expensive part without holding its lock.
    public static func prepare(_ data: Data, current: FlowDecider? = nil) -> FlowDecider? {
        guard let snapshot = try? JSONDecoder().decode(GuardSnapshot.self, from: data) else { return nil }
        guard let current else { return FlowDecider(snapshot: snapshot) }
        return FlowDecider(snapshot: snapshot, reusing: current)
    }

    /// `data` was sent on the connection with accept sequence `connection`.
    public mutating func apply(_ data: Data, connection: UInt64, now: Date) -> (ApplyResult, Persist?) {
        apply(Self.prepare(data), data: data, connection: connection, now: now)
    }

    /// `prepared` is `prepare(data)`; nil when the data did not decode.
    public mutating func apply(_ prepared: FlowDecider?, data: Data, connection: UInt64, now: Date)
        -> (ApplyResult, Persist?)
    {
        guard var prepared else {
            guard ordering.claim(connection: connection) else { return (.rejectedOldConnection, nil) }
            replace(with: .closed)
            acceptedConnection = nil
            appLastSeen = nil
            return (.undecodable, .clearSnapshot)
        }
        let snapshot = prepared.snapshot
        switch ordering.evaluate(revision: snapshot.revision, connection: connection) {
        case .rejectOldConnection:
            return (.rejectedOldConnection, nil)
        case .ignoreStale:
            if acceptedConnection == connection {
                appLastSeen = now
            }
            return (.ignoredStale, nil)
        case .adopt:
            prepared.suspended = startPause(until: snapshot.pausedUntil, now: now)
            if !Self.classifiesAlike(decider.snapshot, snapshot) || decider.suspended != prepared.suspended {
                generation &+= 1
            }
            decider = prepared
            acceptedConnection = connection
            appLastSeen = now
            return (.adopted, .store(data, configured: snapshot.enabled))
        }
    }

    /// Counts only for the connection whose snapshot is in force. Returns whether it counted.
    @discardableResult
    public mutating func heartbeat(connection: UInt64, now: Date) -> Bool {
        guard acceptedConnection == connection else { return false }
        appLastSeen = now
        return true
    }

    /// The app is quitting: the app-absent policy applies at once.
    @discardableResult
    public mutating func appLeaving(connection: UInt64) -> Bool {
        guard acceptedConnection == connection else { return false }
        appLastSeen = nil
        acceptedConnection = nil
        return true
    }

    /// Ends a temporary pause that is due, without any message from the app. Returns true when it ended.
    public mutating func expirePause(now: Date) -> Bool {
        guard decider.suspended, !pauseRuns(until: decider.snapshot.pausedUntil, now: now) else { return false }
        decider.suspended = false
        generation &+= 1
        return true
    }

    /// Records a path update. The first one is the baseline; returns true for a real change.
    @discardableResult
    public mutating func pathUpdate(_ signature: PathSignature, now: Date) -> Bool {
        defer { path = signature }
        guard let previous = path, previous != signature else { return false }
        pathChangedAt = now
        return true
    }

    /// True exactly when traffic has just become paused in allow-only mode since the last call: every
    /// existing flow that is not exempt must then be dropped, whatever its host.
    public mutating func enterStrictPause(now: Date) -> Bool {
        let active = decider.strictPause(now: now, appLastSeen: appLastSeen)
        defer { strictPauseActive = active }
        return active && !strictPauseActive
    }

    /// Whether the strict pause has started or ended since the last `enterStrictPause`, including when
    /// the app came back through heartbeats alone; the caller then runs `enterStrictPause` again.
    public func strictPauseChanged(now: Date) -> Bool {
        decider.strictPause(now: now, appLastSeen: appLastSeen) != strictPauseActive
    }

    /// Traffic is paused in allow-only mode right now.
    public func inStrictPause(now: Date) -> Bool {
        decider.strictPause(now: now, appLastSeen: appLastSeen)
    }

    public func effectivelyBlocked(now: Date) -> Bool {
        decider.effectivelyBlocked(now: now, appLastSeen: appLastSeen)
    }

    public func pathStale() -> Bool {
        decider.pathStale(pathChangedAt)
    }

    /// Whether flow classes computed under `old` still hold under `new` (only time-dependent fields such
    /// as `blocked` or the last good check differ).
    public static func classifiesAlike(_ old: GuardSnapshot, _ new: GuardSnapshot) -> Bool {
        old.enabled == new.enabled && old.mode == new.mode && old.rules == new.rules
            && old.exemptHosts == new.exemptHosts && old.dnsResolvers == new.dnsResolvers
    }

    private mutating func replace(with snapshot: GuardSnapshot) {
        decider = FlowDecider(snapshot: snapshot)
        generation &+= 1
    }
}
