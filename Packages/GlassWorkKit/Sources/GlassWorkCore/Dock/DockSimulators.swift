import Foundation
import Observation

/// One simulated device, as `xcrun simctl list devices --json` reports it.
public struct SimulatorDevice: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    /// "iOS 26.1", "watchOS 26": the runtime the device runs.
    public var runtime: String
    public var isBooted: Bool
    public var lastBooted: Date?

    public init(id: String, name: String, runtime: String, isBooted: Bool, lastBooted: Date? = nil) {
        self.id = id
        self.name = name
        self.runtime = runtime
        self.isBooted = isBooted
        self.lastBooted = lastBooted
    }
}

/// Pure parsing of `simctl` output.
public enum SimulatorParser {
    /// Booted devices first, then the ones used most recently, then by name. Devices a runtime cannot run
    /// (`isAvailable` false) are left out.
    public static func devices(_ json: Data) -> [SimulatorDevice] {
        struct Row: Decodable {
            let udid: String
            let name: String
            let state: String
            let isAvailable: Bool?
            let lastBootedAt: String?
        }
        struct Root: Decodable {
            let devices: [String: [Row]]
        }
        guard let root = try? JSONDecoder().decode(Root.self, from: json) else { return [] }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let plain = ISO8601DateFormatter()
        var result: [SimulatorDevice] = []
        for (runtimeKey, rows) in root.devices {
            let runtime = runtimeName(runtimeKey)
            for row in rows where row.isAvailable ?? true {
                let date = row.lastBootedAt.flatMap { formatter.date(from: $0) ?? plain.date(from: $0) }
                result.append(SimulatorDevice(
                    id: row.udid,
                    name: row.name,
                    runtime: runtime,
                    isBooted: row.state == "Booted",
                    lastBooted: date
                ))
            }
        }
        return result.sorted(by: order)
    }

    private static func order(_ first: SimulatorDevice, _ second: SimulatorDevice) -> Bool {
        if first.isBooted != second.isBooted { return first.isBooted }
        let firstDate = first.lastBooted ?? .distantPast
        let secondDate = second.lastBooted ?? .distantPast
        if firstDate != secondDate { return firstDate > secondDate }
        if first.name != second.name { return first.name < second.name }
        return first.id < second.id
    }

    /// "com.apple.CoreSimulator.SimRuntime.iOS-26-1" gives "iOS 26.1". Anything else is shown as it came.
    static func runtimeName(_ key: String) -> String {
        let prefix = "com.apple.CoreSimulator.SimRuntime."
        guard key.hasPrefix(prefix) else { return key }
        let parts = key.dropFirst(prefix.count).split(separator: "-", maxSplits: 1)
        guard parts.count == 2 else { return String(key.dropFirst(prefix.count)) }
        return "\(parts[0]) \(parts[1].replacingOccurrences(of: "-", with: "."))"
    }
}

/// What the Dock's Simulators widget knows about the simulators on this Mac.
public enum SimulatorState: Sendable, Equatable {
    /// Not read yet.
    case unknown
    case devices([SimulatorDevice])
    /// `xcrun` or `simctl` is not there: Xcode, or its command line tools, are not installed.
    case toolsMissing
    /// `simctl` ran and failed; the text is the first line of what it said.
    case failed(String)
}

/// Lists simulators and starts and stops them. Every call goes through the shared process runner.
@MainActor
@Observable
public final class SimulatorStore {
    private var rawState = SimulatorState.unknown
    public var displayOptions = DeveloperDisplayOptions()
    public private(set) var state: SimulatorState {
        get {
            if case let .devices(rows) = rawState { return .devices(displayOptions.simulators(rows)) }
            return rawState
        }
        set { rawState = newValue }
    }

    @ObservationIgnored private let runner: ProcessRunning
    @ObservationIgnored private var lastRead = Date.distantPast
    @ObservationIgnored private var isReading = false

    static let xcrun = "/usr/bin/xcrun"
    static let open = "/usr/bin/open"
    static let timeout: TimeInterval = 15
    /// The list is read this often while a Simulators widget is in the Dock.
    static let interval: TimeInterval = 30

    public init(runner: ProcessRunning = ProcessRunner()) {
        self.runner = runner
    }

    public var rawDevices: [SimulatorDevice] {
        if case let .devices(rows) = rawState { rows } else { [] }
    }

    public var devices: [SimulatorDevice] {
        if case let .devices(devices) = state { devices } else { [] }
    }

    public var bootedCount: Int {
        devices.count { $0.isBooted }
    }

    /// Reads on the app's slow pace while the widget is wanted.
    public func tick(wanted: Bool, at date: Date) {
        guard wanted, date.timeIntervalSince(lastRead) >= Self.interval else { return }
        Task { await refresh(at: date) }
    }

    public func refresh(at date: Date = Date()) async {
        guard !isReading else { return }
        isReading = true
        defer { isReading = false }
        lastRead = date
        do {
            let output = try await runner.run(
                Self.xcrun, arguments: ["simctl", "list", "devices", "--json"], timeout: Self.timeout
            )
            state = Self.state(for: output)
        } catch ProcessRunnerError.notFound {
            state = .toolsMissing
        } catch {
            state = .failed(String(describing: error))
        }
    }

    /// Words `xcrun` uses when there is no Xcode, or no command line tools, behind it.
    private nonisolated static let missingToolMarkers = [
        "unable to find utility", "no developer tools", "active developer directory",
        "invalid active developer path", "requires xcode",
    ]

    nonisolated static func state(for output: ProcessOutput) -> SimulatorState {
        if output.status == 0 {
            return .devices(SimulatorParser.devices(Data(output.stdout.utf8)))
        }
        let message = output.stderr.isEmpty ? output.stdout : output.stderr
        let lowered = message.lowercased()
        if missingToolMarkers.contains(where: lowered.contains) {
            return .toolsMissing
        }
        let first = message.split(whereSeparator: \.isNewline).first.map(String.init)?
            .trimmingCharacters(in: .whitespaces)
        return .failed(first.flatMap { $0.isEmpty ? nil : $0 } ?? "exit \(output.status)")
    }

    public func boot(_ device: SimulatorDevice) async {
        _ = try? await runner.run(Self.xcrun, arguments: ["simctl", "boot", device.id], timeout: Self.timeout)
        await refresh()
    }

    public func shutdown(_ device: SimulatorDevice) async {
        _ = try? await runner.run(Self.xcrun, arguments: ["simctl", "shutdown", device.id], timeout: Self.timeout)
        await refresh()
    }

    public func shutdownAll() async {
        _ = try? await runner.run(Self.xcrun, arguments: ["simctl", "shutdown", "all"], timeout: Self.timeout)
        await refresh()
    }

    /// Brings the Simulator app forward, showing the booted devices.
    public func openSimulator() async {
        _ = try? await runner.run(Self.open, arguments: ["-a", "Simulator"], timeout: Self.timeout)
    }
}
