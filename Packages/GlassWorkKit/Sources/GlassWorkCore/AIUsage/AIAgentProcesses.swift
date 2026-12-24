import Foundation

/// Which running processes are AI coding agents, for Keep Awake. An agent counts while its program runs; the
/// background servers some of them leave behind for editors and apps do not.
public enum AIAgentProcesses {
    /// The programs people start in a terminal.
    static let agents: Set<String> = [
        "claude", "codex", "gemini", "aider", "copilot", "cursor-agent", "opencode", "droid", "qwen", "goose",
    ]
    /// Folders of the npm packages, for a `node …/cli.js` command line that names only the package.
    static let packages: Set<String> = ["claude-code", "gemini-cli", "opencode-ai", "qwen-code", "copilot"]
    /// Words after the program that start a server or a quick chore rather than an agent at work. Codex's app
    /// server, for one, runs for hours under editors and under the AI Usage module itself.
    static let notWorking: Set<String> = [
        "app-server", "mcp-server", "mcp", "login", "logout", "auth", "update", "doctor", "--version", "-v",
    ]

    /// The short names whose command line has to be read to tell. Native installs of some agents run from a
    /// folder per version, so their short name is the version.
    public static func wantsWords(_ name: String) -> Bool {
        agents.contains(name) || ProcessCommand.isInterpreter(name) || ProcessCommand.isVersion(name)
    }

    public static func isAgent(_ process: ProcessCommand) -> Bool {
        let tool = process.tool
        if agents.contains(tool.name) || tool.path.split(separator: "/")
            .contains(where: { packages.contains(String($0)) })
        {
            return isWorking(tool.arguments)
        }
        // `…/claude/versions/2.1.3` names the agent only in its folder.
        let program = process.words.first?.split(separator: "/").dropLast() ?? []
        if ProcessCommand.isVersion(process.name), program.contains(where: { agents.contains(String($0)) }) {
            return isWorking(Array(process.words.dropFirst()))
        }
        return false
    }

    private static func isWorking(_ arguments: [String]) -> Bool {
        arguments.first.map { !notWorking.contains($0) } ?? true
    }

    public static func isRunning(_ processes: [ProcessCommand], ignoring: Set<String> = []) -> Bool {
        processes.contains { isAgent($0) && !(name(of: $0).map(ignoring.contains) ?? false) }
    }

    /// The tools that can be left out, by program name, in the order of their product names.
    public static var names: [String] {
        agents.sorted { title(of: $0).lowercased() < title(of: $1).lowercased() }
    }

    /// The product name of a tool, for the settings; the program name of a tool that has none here.
    public static func title(of name: String) -> String {
        titles[name] ?? name
    }

    private static let titles = [
        "claude": "Claude Code", "codex": "Codex", "gemini": "Gemini CLI", "aider": "Aider",
        "copilot": "GitHub Copilot CLI", "cursor-agent": "Cursor Agent", "opencode": "OpenCode",
        "droid": "Droid", "qwen": "Qwen Code", "goose": "Goose",
    ]

    /// Which of the tools a process is, by its program, package folder or version folder.
    static func name(of process: ProcessCommand) -> String? {
        let tool = process.tool
        if agents.contains(tool.name) { return tool.name }
        let folders = (tool.path + "/" + (process.words.first ?? "")).split(separator: "/").map(String.init)
        return folders.lazy.compactMap { folder in
            packageNames[folder] ?? (agents.contains(folder) ? folder : nil)
        }.first
    }

    private static let packageNames = [
        "claude-code": "claude", "gemini-cli": "gemini", "opencode-ai": "opencode", "qwen-code": "qwen",
    ]
}
