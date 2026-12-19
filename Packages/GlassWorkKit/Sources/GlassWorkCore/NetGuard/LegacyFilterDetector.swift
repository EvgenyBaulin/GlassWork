import Foundation
import Observation

/// One system extension as `systemextensionsctl list` prints it.
public struct SystemExtensionEntry: Equatable, Sendable {
    public let bundleID: String
    public let version: String
    /// The text in square brackets, such as `activated enabled`.
    public let state: String
    /// The first column: the user has it switched on in System Settings.
    public let isEnabledByUser: Bool

    public init(bundleID: String, version: String, state: String, isEnabledByUser: Bool) {
        self.bundleID = bundleID
        self.version = version
        self.state = state
        self.isEnabledByUser = isEnabledByUser
    }

    /// Loaded and switched on: it filters traffic now. An extension waiting for approval, switched off or being
    /// removed does not.
    public var isRunning: Bool {
        isEnabledByUser && state == "activated enabled"
    }
}

/// Reads the output of `systemextensionsctl list`.
public enum SystemExtensionsParser {
    public static func parse(_ output: String) -> [SystemExtensionEntry] {
        output.split(whereSeparator: \.isNewline).compactMap { line in
            // The column titles ("enabled active teamID bundleID (version) name [state]") look like a row.
            guard !line.hasPrefix("enabled"), let open = line.lastIndex(of: "["), let close = line.lastIndex(of: "]"),
                  open < close
            else {
                return nil
            }
            let words = line[..<open].split(whereSeparator: { $0 == "\t" || $0 == " " })
            // "com.example.filter (1.0/1)": the bundle identifier is the word before the parenthesised version.
            guard let index = words.firstIndex(where: { $0.hasPrefix("(") && $0.hasSuffix(")") }), index > 0 else {
                return nil
            }
            return SystemExtensionEntry(
                bundleID: String(words[index - 1]),
                version: String(words[index].dropFirst().dropLast()),
                state: String(line[line.index(after: open) ..< close]),
                isEnabledByUser: line.first == "*"
            )
        }
    }

    /// Whether the extension with this identifier is filtering traffic now.
    public static func isRunning(_ bundleID: String, in entries: [SystemExtensionEntry]) -> Bool {
        entries.contains { $0.bundleID == bundleID && $0.isRunning }
    }
}

/// Tells whether the filter of the old, separate SafeNet app is still on next to GlassWork's own.
@MainActor @Observable
public final class LegacyFilterDetector {
    /// The old app's network filter.
    public nonisolated static let legacyBundleID = "com.odbo.SafeNet.filter"
    nonisolated static let tool = "/usr/bin/systemextensionsctl"

    public private(set) var isDetected = false
    @ObservationIgnored private let runner: any ProcessRunning

    public init(runner: any ProcessRunning = ProcessRunner()) {
        self.runner = runner
    }

    /// A failed or slow command leaves the last answer as it was.
    public func refresh() async {
        guard let output = try? await runner.run(Self.tool, arguments: ["list"], timeout: 5),
              output.status == 0
        else { return }
        isDetected = SystemExtensionsParser.isRunning(
            Self.legacyBundleID,
            in: SystemExtensionsParser.parse(output.stdout)
        )
    }
}
