import Foundation

/// How worrying a reading is.
public enum HealthLevel: Int, Comparable, Sendable {
    case normal, elevated, high

    public static func < (left: Self, right: Self) -> Bool {
        left.rawValue < right.rawValue
    }
}

/// One line of the Mac Health widget: what was looked at, how it stands and the figures behind it.
public struct HealthCheck: Equatable, Identifiable, Sendable {
    public enum Kind: String, CaseIterable, Sendable {
        case heat, memory, swap, disk, battery, timeMachine
    }

    public let kind: Kind
    public let level: HealthLevel
    /// The figure the check judged: degrees, bytes, a share or days, by kind.
    public let value: Double
    /// A second figure when the line needs one: the disk's size, the battery's cycle count or the fans' load.
    public let other: Double?
    /// How full a bar should be drawn, for the kinds that have one.
    public let fill: Double?

    public var id: Kind {
        kind
    }
}

/// What to suggest when something needs a look.
public enum HealthAdvice: Sendable, Equatable {
    case restart, freeDiskSpace, coolDown, batteryService, backUp
}

/// Turns a snapshot into health checks. Pure: only data the app already collects, and the same snapshot always
/// reads the same.
public struct MacHealthReport: Equatable, Sendable {
    public static let hotCelsius = 80.0
    public static let veryHotCelsius = 95.0
    public static let heavySwap = 4.0 * 1_073_741_824
    public static let hugeSwap = 16.0 * 1_073_741_824
    public static let swapScale = 8.0 * 1_073_741_824
    public static let lowDiskShare = 0.2
    public static let criticalDiskShare = 0.1
    public static let weakBatteryHealth = 0.8
    public static let wornBatteryHealth = 0.7
    public static let quietFanLoad = 0.35
    public static let fastFanLoad = 0.7
    public static let staleBackupDays = 7.0
    public static let oldBackupDays = 30.0

    public let checks: [HealthCheck]

    public init(snapshot: WidgetSnapshot, now: Date) {
        checks = [
            Self.heat(snapshot.sensors),
            Self.memory(snapshot.memory),
            snapshot.displayOptions(.memory).values.flag(ItemOption.showsSwap, default: true) ? Self
                .swap(snapshot.memory) : nil,
            Self.disk(snapshot.volumes),
            snapshot.displayOptions(.battery).showsHealth ? Self.battery(snapshot.battery) : nil,
            Self.timeMachine(snapshot.timeMachine, now: now),
        ].compactMap(\.self)
    }

    /// The checks that are not normal, worst first.
    public var flagged: [HealthCheck] {
        checks.filter { $0.level != .normal }.sorted { $0.level > $1.level }
    }

    public var needsAttention: Bool {
        !flagged.isEmpty
    }

    /// What to do about the flagged checks, each suggestion once, in the order they matter.
    public var advice: [HealthAdvice] {
        var result: [HealthAdvice] = []
        func add(_ item: HealthAdvice) {
            if !result.contains(item) {
                result.append(item)
            }
        }
        for check in flagged {
            switch check.kind {
            case .memory, .swap: add(.restart)
            case .disk: add(.freeDiskSpace)
            case .heat: add(.coolDown)
            case .battery: add(.batteryService)
            case .timeMachine: add(.backUp)
            }
        }
        return result.sorted { Self.rank($0) < Self.rank($1) }
    }

    private static func rank(_ advice: HealthAdvice) -> Int {
        switch advice {
        case .restart: 0
        case .freeDiskSpace: 1
        case .coolDown: 2
        case .batteryService: 3
        case .backUp: 4
        }
    }

    private static func heat(_ sensors: SensorSample?) -> HealthCheck? {
        let cores = sensors?.readings.filter { $0.group == .cpuPerformance || $0.group == .cpuEfficiency }
        guard let hottest = cores?.map(\.celsius).max() else { return nil }
        let level: HealthLevel = hottest >= veryHotCelsius ? .high : hottest >= hotCelsius ? .elevated : .normal
        // How hard the fastest fan works, as a share of its top speed; nil on a Mac without fans or without readings.
        let load = sensors?.fans.filter { $0.maximum > 0 }.map { $0.rpm / $0.maximum }.max()
        return HealthCheck(kind: .heat, level: level, value: hottest, other: load, fill: nil)
    }

    private static func memory(_ memory: MemorySample?) -> HealthCheck? {
        guard let memory else { return nil }
        let level: HealthLevel = switch memory.pressure {
        case .normal: .normal
        case .warning: .elevated
        case .critical: .high
        }
        return HealthCheck(kind: .memory, level: level, value: memory.usedShare, other: nil, fill: nil)
    }

    private static func swap(_ memory: MemorySample?) -> HealthCheck? {
        guard let memory else { return nil }
        let used = Double(memory.swapUsed)
        let level: HealthLevel = used >= hugeSwap ? .high : used >= heavySwap ? .elevated : .normal
        let fill = min(used / max(Double(memory.swapTotal), swapScale), 1)
        return HealthCheck(kind: .swap, level: level, value: used, other: Double(memory.swapTotal), fill: fill)
    }

    /// The startup disk, which the app lists first.
    private static func disk(_ volumes: [DiskVolume]) -> HealthCheck? {
        guard let volume = volumes.first, volume.total > 0 else { return nil }
        let share = volume.freeShare
        let level: HealthLevel = share < criticalDiskShare ? .high : share < lowDiskShare ? .elevated : .normal
        return HealthCheck(
            kind: .disk, level: level, value: Double(volume.free), other: Double(volume.total), fill: 1 - share
        )
    }

    private static func battery(_ battery: BatterySample?) -> HealthCheck? {
        guard let health = battery?.health else { return nil }
        let level: HealthLevel = health < wornBatteryHealth ? .high : health < weakBatteryHealth ? .elevated : .normal
        return HealthCheck(
            kind: .battery, level: level, value: health, other: battery?.cycleCount.map(Double.init), fill: nil
        )
    }

    private static func timeMachine(_ status: TimeMachineStatus?, now: Date) -> HealthCheck? {
        guard let status, status.state != .notConfigured, status.state != .needsPermission,
              let last = status.lastBackup
        else { return nil }
        let days = max(now.timeIntervalSince(last), 0) / 86400
        let level: HealthLevel = days >= oldBackupDays ? .high : days >= staleBackupDays ? .elevated : .normal
        return HealthCheck(kind: .timeMachine, level: level, value: days, other: nil, fill: nil)
    }
}
