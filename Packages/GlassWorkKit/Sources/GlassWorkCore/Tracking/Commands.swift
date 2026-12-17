import Foundation

/// The user's own command, run at a click from a widget.
public struct UserCommand: Codable, Sendable, Equatable, Identifiable {
    public var id = UUID()
    public var name: String
    public var command: String
    public var directory: String?
    public var timeout: TimeInterval = 300
    /// Destructive commands ask first; a stray click on a widget must not run them.
    public var asksFirst = false

    public init(name: String, command: String) {
        self.name = name
        self.command = command
    }
}

public struct CommandResult: Codable, Sendable, Equatable {
    public var status: Int32
    public var duration: TimeInterval
    public var tail: String
    public var finishedAt: Date
    /// The end of the output, capped so the widget snapshot stays small. Nil in results from earlier versions.
    public var output: String?
    /// The user stopped it from a widget, so a non-zero status is not a failure. Nil in earlier results.
    public var wasStopped: Bool?

    /// What is kept of a command's output for the widget to show.
    public static let outputLimit = 4000

    /// The last characters of the output, cut at a line start when there is one.
    public static func capped(_ output: String, limit: Int = outputLimit) -> String {
        guard output.count > limit else { return output }
        let tail = output.suffix(limit)
        if let newline = tail.firstIndex(of: "\n") {
            return String(tail[tail.index(after: newline)...])
        }
        return String(tail)
    }

    public init(
        status: Int32,
        duration: TimeInterval,
        tail: String,
        finishedAt: Date,
        output: String? = nil,
        wasStopped: Bool? = nil
    ) {
        self.status = status
        self.duration = duration
        self.tail = tail
        self.finishedAt = finishedAt
        self.output = output
        self.wasStopped = wasStopped
    }

    /// Last lines of output, enough to see why a command failed.
    public static func tail(of output: String, lines: Int = 4) -> String {
        output.split(separator: "\n", omittingEmptySubsequences: true).suffix(lines).joined(separator: "\n")
    }
}

public enum CommandRunner {
    public static func run(
        _ command: UserCommand,
        using runner: ProcessRunning = ProcessRunner(),
        onOutput: @escaping @Sendable (String) async -> Void = { _ in },
        onStart: @escaping @Sendable (Int32) -> Void = { _ in }
    ) async -> CommandResult {
        let start = Date()
        // Quoting stops the shell from expanding `~`, so it is done here.
        let folder = command.directory.map { NSString(string: $0).expandingTildeInPath }
        let script = folder.map { "cd \(quoted($0)) && \(command.command)" } ?? command.command
        let output: ProcessOutput?
        do {
            output = try await runner.run(
                "/bin/zsh", arguments: ["-lc", script], timeout: command.timeout, onStart: onStart
            )
        } catch let ProcessRunnerError.timedOut(_, captured) {
            // Stopped and timed-out processes can still have useful diagnostic output.
            output = captured.map { ProcessOutput(status: -1, stdout: $0.stdout, stderr: $0.stderr) }
        } catch {
            output = nil
        }
        let text = (output?.stdout ?? "") + (output?.stderr ?? "")
        await onOutput(text)
        return CommandResult(
            status: output?.status ?? -1,
            duration: Date().timeIntervalSince(start),
            tail: CommandResult.tail(of: text),
            finishedAt: Date(),
            output: CommandResult.capped(text)
        )
    }

    /// A `.command` file that Terminal runs: the command in its folder, then a shell is left open to read the output.
    public static func terminalScript(for command: UserCommand) -> String {
        let folder = command.directory.map { NSString(string: $0).expandingTildeInPath }
        let change = folder.map { "cd \(quoted($0)) || exit 1\n" } ?? ""
        return "#!/bin/zsh -l\n\(change)\(command.command)\nexec zsh -l\n"
    }

    static func quoted(_ path: String) -> String {
        "'" + path.replacing("'", with: "'\\''") + "'"
    }
}

public enum EndpointMethod: String, Codable, Sendable, CaseIterable {
    case get = "GET"
    case head = "HEAD"
}

/// A site or API to watch.
public struct Endpoint: Codable, Sendable, Equatable, Identifiable {
    public static let intervalRange: ClosedRange<TimeInterval> = 10 ... 3600
    public static let timeoutRange: ClosedRange<TimeInterval> = 1 ... 60

    public var id = UUID()
    public var url: URL
    public var interval: TimeInterval = 60
    public var expectedStatus = 200
    public var method = EndpointMethod.get
    public var timeout: TimeInterval = 10

    public init(url: URL) {
        self.url = url
    }

    /// Endpoints saved before the method and timeout existed keep working with the old fixed values.
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        url = try values.decode(URL.self, forKey: .url)
        interval = try values.decodeIfPresent(TimeInterval.self, forKey: .interval) ?? 60
        expectedStatus = try values.decodeIfPresent(Int.self, forKey: .expectedStatus) ?? 200
        method = (try? values.decodeIfPresent(EndpointMethod.self, forKey: .method)) ?? .get
        timeout = try values.decodeIfPresent(TimeInterval.self, forKey: .timeout) ?? 10
    }

    /// Whether the last check is older than the interval, so a heartbeat does not hit every site every time.
    public func isDue(lastCheck: Date?, at date: Date) -> Bool {
        guard let lastCheck else { return true }
        return date.timeIntervalSince(lastCheck) >= interval - 5
    }
}

public struct EndpointCheck: Codable, Sendable, Equatable {
    public var date: Date
    public var status: Int?
    public var milliseconds: Double?

    public func isUp(expected: Int) -> Bool {
        status == expected
    }
}

public enum EndpointChecker {
    /// Errors that say this Mac has no connection, not that the site is down.
    private static let offlineCodes: [URLError.Code] = [
        .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff,
    ]

    public static func check(_ endpoint: Endpoint, session: URLSession = .shared) async -> EndpointCheck {
        await probe(endpoint, session: session) ?? EndpointCheck(date: Date(), status: nil, milliseconds: nil)
    }

    /// Nil when this Mac is offline: nothing was learnt about the site, so nothing is recorded.
    public static func probe(_ endpoint: Endpoint, session: URLSession = .shared) async -> EndpointCheck? {
        let start = Date()
        var request = URLRequest(
            url: endpoint.url,
            timeoutInterval: min(
                max(endpoint.timeout, Endpoint.timeoutRange.lowerBound),
                Endpoint.timeoutRange.upperBound
            )
        )
        request.httpMethod = endpoint.method.rawValue
        let response: URLResponse
        do {
            (_, response) = try await session.data(for: request)
        } catch {
            if isOffline(error) {
                return nil
            }
            return EndpointCheck(date: start, status: nil, milliseconds: nil)
        }
        return EndpointCheck(
            date: start,
            status: (response as? HTTPURLResponse)?.statusCode,
            milliseconds: Date().timeIntervalSince(start) * 1000
        )
    }

    static func isOffline(_ error: any Error) -> Bool {
        guard let code = (error as? URLError)?.code else { return false }
        return offlineCodes.contains(code)
    }
}
