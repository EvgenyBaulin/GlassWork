import Foundation

/// What the Shortcuts widget knows about the user's shortcuts.
public enum ShortcutsState: Equatable, Sendable {
    case loading
    case ready([String])
    /// The tool answered and there are none.
    case none
    /// The tool is missing, timed out or failed.
    case unavailable
}

public enum ShortcutRunResult: Equatable, Sendable {
    case done, failed, timedOut
}

/// Lists and runs shortcuts through the `shortcuts` tool. Names are passed as separate arguments, never through a
/// shell.
public struct ShortcutsClient: Sendable {
    public static let executable = "/usr/bin/shortcuts"
    public static let listTimeout: TimeInterval = 8
    public static let runTimeout: TimeInterval = 120
    /// The card has room for this many buttons.
    public static let shownCount = 6

    private let runner: any ProcessRunning

    public init(runner: any ProcessRunning = ProcessRunner()) {
        self.runner = runner
    }

    /// One name per line. A name that starts with a dash is left out: the tool would read it as an option.
    public static func parseList(_ output: String) -> [String] {
        var seen: Set<String> = []
        return output.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("-") && seen.insert($0).inserted }
    }

    public func list() async -> ShortcutsState {
        guard let output = try? await runner.run(Self.executable, arguments: ["list"], timeout: Self.listTimeout),
              output.status == 0
        else { return .unavailable }
        let names = Self.parseList(output.stdout)
        return names.isEmpty ? .none : .ready(names)
    }

    public func run(_ name: String) async -> ShortcutRunResult {
        guard !name.isEmpty, !name.hasPrefix("-") else { return .failed }
        do {
            let output = try await runner.run(Self.executable, arguments: ["run", name], timeout: Self.runTimeout)
            return output.status == 0 ? .done : .failed
        } catch ProcessRunnerError.timedOut {
            return .timedOut
        } catch {
            return .failed
        }
    }

    /// The button colours of the design, in its order; a shortcut gets the next one by its place in the list.
    public static let colourCount = 6
}
