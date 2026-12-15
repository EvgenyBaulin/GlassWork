import Foundation

/// Corrects what the files say. `AILiveLimits` asks the tools themselves (`claude -p /usage`,
/// `codex app-server`); nothing here reads a token or the Keychain or opens a connection of its own.
/// `AIUsageCollector` calls this for every tool it found.
public protocol AILimitProvider: Sendable {
    func refined(_ usage: AIToolUsage) async -> AIToolUsage
}

/// The default: local numbers stand as they are.
public struct LocalFilesOnly: AILimitProvider {
    public init() {}

    public func refined(_ usage: AIToolUsage) async -> AIToolUsage {
        usage
    }
}

/// Reads usage counters from the tools' own files. Other files in their folders, such as login
/// details, are never opened; a tool without a known usage file is only checked for presence.
public struct AIUsageCollector: Sendable {
    private let runner: ProcessRunning
    private let home: URL
    private let limits: AILimitProvider
    private let locate: @Sendable (String) -> String?

    /// Session logs tried before giving up on finding limits.
    private static let logsToScan = 5
    private static let codexCache = UsageFileCache<AIToolUsage>()
    /// Keep the existing size bound for both plain and compressed logs.
    private static let largestLog = 16 * 1024 * 1024

    public init(
        runner: ProcessRunning,
        home: String = NSHomeDirectory(),
        limits: AILimitProvider = LocalFilesOnly(),
        locate: @escaping @Sendable (String) -> String? = { ToolLocator.find($0) }
    ) {
        self.runner = runner
        self.home = URL(filePath: home)
        self.limits = limits
        self.locate = locate
    }

    /// `skipping` lists tools switched off in Settings; they are not looked for at all.
    public func read(
        at date: Date = Date(),
        calendar: Calendar = .current,
        skipping off: Set<AITool> = []
    ) async -> AIUsageReading {
        var tools: [AIToolUsage] = []
        for tool in AITool.allCases where !off.contains(tool) && isInstalled(tool) {
            await tools.append(limits.refined(usage(of: tool, at: date, calendar: calendar)))
        }
        return AIUsageReading(tools: tools, readAt: date).excluding(off)
    }

    private func isInstalled(_ tool: AITool) -> Bool {
        let (paths, command): ([String], String) = switch tool {
        case .claudeCode: ([".claude/usage-latest.json", ".claude/projects"], "claude")
        case .codex: ([".codex/sessions"], "codex")
        // A bare `~/.gemini` also appears with other Google tools.
        case .geminiCLI: ([".gemini/settings.json", ".gemini/tmp"], "gemini")
        case .openCode: ([".local/share/opencode", ".config/opencode"], "opencode")
        case .copilotCLI: ([".copilot"], "copilot")
        case .droid: ([".factory"], "droid")
        }
        let exists = paths.contains { FileManager.default.fileExists(atPath: home.appending(path: $0).path) }
        return exists || locate(command) != nil
    }

    private func usage(of tool: AITool, at date: Date, calendar: Calendar) async -> AIToolUsage {
        switch tool {
        case .claudeCode: claudeUsage()
        case .codex: await codexUsage()
        case .copilotCLI: await copilotUsage(at: date, calendar: calendar)
        default: AIToolUsage(tool: tool)
        }
    }

    private func claudeUsage() -> AIToolUsage {
        let file = home.appending(path: ".claude/usage-latest.json")
        guard FileManager.default.fileExists(atPath: file.path) else { return AIToolUsage(tool: .claudeCode) }
        guard let data = try? Data(contentsOf: file), let usage = ClaudeUsageParser.usage(data) else {
            return AIToolUsage(tool: .claudeCode, isUnreadable: true)
        }
        return usage
    }

    /// Spend from this Mac's session files, plus the plan's monthly limit when `gh` is signed in.
    private func copilotUsage(at date: Date, calendar: Calendar) async -> AIToolUsage {
        var usage = CopilotUsageReader.read(home: home, at: date, calendar: calendar)
        guard let github = locate("gh"),
              let output = try? await runner.run(
                  github,
                  arguments: CopilotQuota.arguments,
                  timeout: CopilotQuota.timeout
              ),
              output.status == 0,
              let window = CopilotQuota.window(from: output.stdout)
        else { return usage }
        usage.windows = [window]
        usage.isUnreadable = false
        usage.updatedAt = date
        usage.source = .tool
        return usage
    }

    func codexUsage(cache: UsageFileCache<AIToolUsage> = AIUsageCollector.codexCache) async -> AIToolUsage {
        let logs = Self.newestLogs(in: home.appending(path: ".codex/sessions"), limit: Self.logsToScan)
        let files = logs.compactMap { UsageFile(url: $0) }
        cache.retain(files)
        var isUnreadable = false
        for log in logs {
            let file = files.first { $0.url == log }
            if let file, let cached = cache.cached(file) {
                if let usage = cached.value { return usage }
                continue
            }
            do {
                let usage = try await readCodexLog(log)
                if let file, UsageFile(url: log) == file { cache.store(usage, for: file) }
                if let usage { return usage }
            } catch {
                isUnreadable = true
            }
        }
        return AIToolUsage(tool: .codex, isUnreadable: isUnreadable)
    }

    private func readCodexLog(_ log: URL) async throws -> AIToolUsage? {
        let size = (try? log.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        guard size <= Self.largestLog else { throw UsageLogLines.ReadError.tooLarge }
        guard log.pathExtension == "zst" else {
            return try autoreleasepool { try CodexUsageParser.usage(file: log) }
        }
        // The system has no zstd decoder; the logs stay unread on a Mac without the command.
        guard let zstd = locate("zstd") else { throw ProcessRunnerError.notFound("zstd") }
        let arguments = ["-dc", "--", log.path(percentEncoded: false)]
        let output = try await runner.run(zstd, arguments: arguments, timeout: 10)
        guard output.status == 0 else { throw ProcessRunnerError.endedWithoutAnswer(zstd) }
        return autoreleasepool { CodexUsageParser.usage(in: output.stdout) }
    }

    /// Logs live in `YYYY/MM/DD` folders and their names start with the time, so names sort by age.
    static func newestLogs(in root: URL, limit: Int) -> [URL] {
        var result: [URL] = []
        for year in folders(in: root) {
            for month in folders(in: year) {
                for day in folders(in: month) {
                    result += contents(of: day).filter(isLog)
                    if result.count >= limit {
                        return Array(result.prefix(limit))
                    }
                }
            }
        }
        return result
    }

    private static func isLog(_ url: URL) -> Bool {
        let name = url.lastPathComponent
        return name.hasPrefix("rollout-") && (name.hasSuffix(".jsonl") || name.hasSuffix(".jsonl.zst"))
    }

    private static func folders(in url: URL) -> [URL] {
        contents(of: url).filter(\.hasDirectoryPath)
    }

    private static func contents(of url: URL) -> [URL] {
        let items = try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)
        return (items ?? []).sorted { $0.lastPathComponent > $1.lastPathComponent }
    }
}
