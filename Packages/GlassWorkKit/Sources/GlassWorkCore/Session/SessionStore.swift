import Darwin
import Foundation

public enum SessionRestoreBehavior: String, Codable, CaseIterable, Sendable {
    case withUndo, silently, never
}

/// Temporary choices, separate from preferences and shared widget data.
public struct SessionState: Codable, Equatable, Sendable {
    public struct Everyday: Codable, Equatable, Sendable {
        public var keepAwake = false
        public var keepAwakeEnds: Date?
        public var timers: [CountdownTimer] = []
        public var finishedTimers: [FinishedTimer] = []
        public var stopwatch = Stopwatch()

        public init() {}

        public init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            keepAwake = (try? values.decode(Bool.self, forKey: .keepAwake)) ?? false
            keepAwakeEnds = try? values.decode(Date.self, forKey: .keepAwakeEnds)
            timers = (try? values.decode([Lossy<CountdownTimer>].self, forKey: .timers))?.compactMap(\.value) ?? []
            finishedTimers = (try? values.decode([Lossy<FinishedTimer>].self, forKey: .finishedTimers))?
                .compactMap(\.value) ?? []
            stopwatch = (try? values.decode(Stopwatch.self, forKey: .stopwatch)) ?? Stopwatch()
        }
    }

    public struct Fans: Codable, Equatable, Sendable {
        public var mode: FanMode = .auto
        public init(mode: FanMode = .auto) { self.mode = mode }
    }

    public struct Charging: Codable, Equatable, Sendable {
        public var isToppingUp = false
        public init(isToppingUp: Bool = false) { self.isToppingUp = isToppingUp }
    }

    public struct NetGuard: Codable, Equatable, Sendable {
        public var pauseEnds: Date?
        public init(pauseEnds: Date? = nil) { self.pauseEnds = pauseEnds }
    }

    public var version = 1
    public var bootTime: Date?
    public var everyday = Everyday()
    public var fans = Fans()
    public var charging = Charging()
    public var netGuard = NetGuard()

    public init(bootTime: Date? = nil) { self.bootTime = bootTime }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        version = (try? values.decode(Int.self, forKey: .version)) ?? 1
        bootTime = try? values.decode(Date.self, forKey: .bootTime)
        everyday = (try? values.decode(Everyday.self, forKey: .everyday)) ?? Everyday()
        fans = (try? values.decode(Fans.self, forKey: .fans)) ?? Fans()
        charging = (try? values.decode(Charging.self, forKey: .charging)) ?? Charging()
        netGuard = (try? values.decode(NetGuard.self, forKey: .netGuard)) ?? NetGuard()
    }

    private struct Lossy<Value: Decodable>: Decodable {
        let value: Value?
        init(from decoder: any Decoder) { value = try? Value(from: decoder) }
    }
}

/// No side effects: deadlines use wall time, while sensitive overrides require the same boot.
public struct SessionRestorePlan: Equatable, Sendable {
    public var state: SessionState
    public var finishedWhileAway: [CountdownTimer] = []

    public init(
        saved: SessionState, bootTime: Date?, now: Date,
        behavior: SessionRestoreBehavior = .withUndo, batteryPercent: Double? = nil
    ) {
        state = SessionState(bootTime: bootTime)
        guard behavior != .never, saved.version == 1 else { return }
        state = saved
        state.bootTime = bootTime
        // kern.boottime moves by seconds when the system clock is stepped, a real reboot by minutes at least.
        let sameBoot = bootTime.flatMap { current in
            saved.bootTime.map { abs($0.timeIntervalSince(current)) < Self.bootTimeTolerance }
        } ?? false
        if !sameBoot {
            state.fans = .init()
            state.netGuard = .init()
        }
        if let end = state.everyday.keepAwakeEnds, end <= now {
            state.everyday.keepAwake = false
        }
        if !state.everyday.keepAwake { state.everyday.keepAwakeEnds = nil }
        if let end = state.netGuard.pauseEnds, end <= now { state.netGuard.pauseEnds = nil }
        if let batteryPercent, batteryPercent >= 100 { state.charging.isToppingUp = false }
        let known = Set(state.everyday.finishedTimers.map(\.id))
        finishedWhileAway = state.everyday.timers.filter { $0.isFinished(at: now) && !known.contains($0.id) }
        state.everyday.timers.removeAll { $0.isFinished(at: now) }
        let finished = finishedWhileAway.map { FinishedTimer($0, finishedAt: $0.endDate ?? now) }
        state.everyday.finishedTimers = Array(
            (finished.reversed() + state.everyday.finishedTimers).prefix(EverydayData.finishedLimit)
        )
    }

    static let bootTimeTolerance: TimeInterval = 120

    /// Timers dismissed or finished before the restart are history, not something the restart restored.
    public var hasRestoredState: Bool {
        let everyday = state.everyday
        return everyday.keepAwake || !everyday.timers.isEmpty || !finishedWhileAway.isEmpty
            || everyday.stopwatch != Stopwatch() || state.fans.mode != .auto
            || state.charging.isToppingUp || state.netGuard.pauseEnds != nil
    }
}

/// A small atomic file beside settings.json. Unknown fields and damaged sections are harmless.
public struct SessionStore: Sendable {
    public let url: URL

    public init(url: URL = SettingsFile.defaultURL.deletingLastPathComponent().appending(path: "session.json")) {
        self.url = url
    }

    public func load() throws -> SessionState? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try JSONDecoder().decode(SessionState.self, from: Data(contentsOf: url))
    }

    public func save(_ state: SessionState) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(state)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }

    /// Nil means the boot could not be established: sensitive overrides then stay off.
    public static func bootTime() -> Date? {
        var value = timeval()
        var size = MemoryLayout<timeval>.size
        guard sysctlbyname("kern.boottime", &value, &size, nil, 0) == 0 else { return nil }
        return Date(timeIntervalSince1970: Double(value.tv_sec) + Double(value.tv_usec) / 1_000_000)
    }
}
