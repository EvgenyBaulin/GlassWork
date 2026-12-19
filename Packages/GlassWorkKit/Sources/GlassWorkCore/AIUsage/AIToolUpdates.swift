import Foundation

public struct AIToolUpdateSource: UpdateSource {
    public let id = UpdateSourceID.codingTools
    public let timeout: TimeInterval = 90
    public let commands: UpdateCommandReader
    public let http: any UpdateHTTPReading
    public let resolvedPath: @Sendable (String) -> String

    public init(
        commands: UpdateCommandReader = UpdateCommandReader(), http: any UpdateHTTPReading = UpdateHTTPClient(),
        resolvedPath: @escaping @Sendable (String) -> String = { URL(filePath: $0).resolvingSymlinksInPath().path }
    ) {
        self.commands = commands
        self.http = http
        self.resolvedPath = resolvedPath
    }

    public enum Tool: String, Sendable, CaseIterable {
        case claude, codex, gemini, copilot, opencode, aider

        public var name: String {
            switch self {
            case .claude: "Claude Code"
            case .codex: "Codex CLI"
            case .gemini: "Gemini CLI"
            case .copilot: "GitHub Copilot CLI"
            case .opencode: "OpenCode"
            case .aider: "Aider"
            }
        }

        var npmPackage: String? {
            switch self {
            case .claude: "@anthropic-ai/claude-code"
            case .codex: "@openai/codex"
            case .gemini: "@google/gemini-cli"
            case .copilot: "@github/copilot"
            case .opencode: "opencode-ai"
            case .aider: nil
            }
        }

        var brewToken: String {
            switch self {
            case .claude: "claude-code"
            case .gemini: "gemini-cli"
            default: rawValue
            }
        }
    }

    public func check() async throws -> [AvailableUpdate] {
        var updates: [AvailableUpdate] = []
        var failures: [String] = []
        for tool in Tool.allCases {
            try Task.checkCancellation()
            guard let executable = executable(for: tool) else { continue }
            do {
                if let update = try await check(tool: tool, executable: executable) { updates.append(update) }
            } catch is CancellationError {
                throw CancellationError()
            } catch { failures.append("\(tool.name): \(error)") }
        }
        if !failures.isEmpty { throw UpdateSourceFailure(updates: updates, messages: failures) }
        return updates
    }

    private func check(tool: Tool, executable: String) async throws -> AvailableUpdate? {
        guard let output = try await commands.read(executable, ["--version"]),
              let installed = Self.parseInstalledVersion(output)
        else { return nil }
        let path = resolvedPath(executable)
        let package = tool == .opencode && UpdateVersion.compare(installed, "2") != .orderedAscending
            ? "@opencode/cli" : tool.npmPackage
        let registry = Self.registryURL(tool: tool, package: package, path: path)
        guard let latest = try await latestVersion(at: registry, tool: tool),
              UpdateVersion.isNewer(latest, than: installed)
        else { return nil }
        var keys: Set = ["brew:\(tool.brewToken)"]
        if let package { keys.insert("package:npm:\(package)") }
        if tool == .aider { keys.insert("package:pypi:aider-chat") }
        return AvailableUpdate(
            id: "coding-tool:\(tool.rawValue)", source: id, name: tool.name,
            installedVersion: installed, latestVersion: latest,
            action: action(tool: tool, package: package, executable: executable, path: path),
            deduplicationKeys: keys
        )
    }

    private func latestVersion(at registry: URL, tool: Tool) async throws -> String? {
        let data = try await http.get(registry, timeout: 8)
        return try autoreleasepool { try Self.latestVersion(data, tool: tool, registry: registry) }
    }

    private func executable(for tool: Tool) -> String? {
        if let path = commands.resolve(tool.rawValue) { return path }
        let home = FileManager.default.homeDirectoryForCurrentUser
        let directories = [".local/bin", ".npm-global/bin", ".bun/bin", ".opencode/bin"]
        return directories.lazy.compactMap {
            commands.resolve(home.appending(path: $0).appending(path: tool.rawValue).path)
        }.first
    }

    private static func latestVersion(_ data: Data, tool: Tool, registry: URL) throws -> String? {
        if tool == .aider { return try PipxUpdateSource.parseLatest(data) }
        if registry.host == "api.github.com" { return try parseRelease(data) }
        return try parseNPM(data)
    }

    public static func parseInstalledVersion(_ output: String) -> String? {
        guard let range = output.range(
            of: #"\d+\.\d+(?:\.\d+)*(?:-[0-9A-Za-z.-]+)?(?:\+[0-9A-Za-z.-]+)?"#,
            options: .regularExpression
        ) else { return nil }
        return String(output[range])
    }

    public static func parseNPM(_ data: Data) throws -> String {
        struct Latest: Decodable { let version: String }
        return try JSONDecoder().decode(Latest.self, from: data).version
    }

    public static func parseRelease(_ data: Data) throws -> String? {
        struct Release: Decodable {
            let tagName: String
            let prerelease: Bool
            let draft: Bool
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let release = try decoder.decode(Release.self, from: data)
        guard !release.prerelease, !release.draft else { return nil }
        return parseInstalledVersion(release.tagName)
    }

    private static func registryURL(tool: Tool, package: String?, path: String) -> URL {
        if tool == .aider { return URL(string: "https://pypi.org/pypi/aider-chat/json")! }
        if tool == .codex, !path.contains("/node_modules/") {
            return URL(string: "https://api.github.com/repos/openai/codex/releases/latest")!
        }
        return URL(string: "https://registry.npmjs.org")!.appending(path: package ?? "").appending(path: "latest")
    }

    private func action(tool: Tool, package: String?, executable: String, path: String) -> UpdateAction {
        if path.contains("/Cellar/") || path.contains("/Caskroom/"), let brew = commands.resolve("brew") {
            return .command(argv: [brew, "upgrade", tool.brewToken], needsTerminal: path.contains("/Caskroom/"))
        }
        if let package, path.contains("/node_modules/"), let npm = commands.resolve("npm") {
            return .command(argv: [npm, "install", "-g", "\(package)@latest"], needsTerminal: true)
        }
        switch tool {
        case .claude:
            return .command(argv: [executable, "update"], needsTerminal: false)
        case .opencode:
            return .command(argv: [executable, "upgrade"], needsTerminal: true)
        case .aider:
            if path.contains("/pipx/venvs/"), let pipx = commands.resolve("pipx") {
                let environment = URL(filePath: path).deletingLastPathComponent().deletingLastPathComponent()
                    .lastPathComponent
                return .command(argv: [pipx, "upgrade", environment], needsTerminal: false)
            }
            let python = URL(filePath: path).deletingLastPathComponent().appending(path: "python").path
            if let python = commands.resolve(python) {
                return .command(
                    argv: [python, "-m", "pip", "install", "--upgrade", "aider-chat"], needsTerminal: true
                )
            }
            return .openURL(URL(string: "https://aider.chat/docs/install.html")!)
        case .gemini, .copilot:
            // A standalone install must not create a second installation through a guessed package manager.
            return .openURL(URL(
                string: tool == .gemini
                    ? "https://github.com/google-gemini/gemini-cli/releases/latest"
                    : "https://github.com/github/copilot-cli/releases/latest"
            )!)
        case .codex:
            return .openURL(URL(string: "https://github.com/openai/codex/releases/latest")!)
        }
    }
}

public extension UpdateSources {
    static func standard(
        commands: UpdateCommandReader = UpdateCommandReader(), http: any UpdateHTTPReading = UpdateHTTPClient(),
        catalog: any UpdateAppReading = UpdateAppCatalog(), greedyCasks: Bool = false
    ) -> [any UpdateSource] {
        base(commands: commands, http: http, catalog: catalog, greedyCasks: greedyCasks)
            + [AIToolUpdateSource(commands: commands, http: http)]
    }
}
