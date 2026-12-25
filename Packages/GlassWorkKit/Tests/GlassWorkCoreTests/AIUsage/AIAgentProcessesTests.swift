@testable import GlassWorkCore
import Testing

struct AIAgentProcessesTests {
    private func agent(_ name: String, _ words: String = "") -> Bool {
        AIAgentProcesses.isAgent(ProcessCommand(name: name, words: words.split(separator: " ").map(String.init)))
    }

    @Test func agentsAreFoundByName() {
        #expect(agent("codex", "codex"))
        #expect(agent("aider"))
        #expect(agent("cursor-agent", "cursor-agent -p fix"))
        #expect(agent("opencode", "opencode"))
    }

    /// A native install runs from `~/.local/share/claude/versions/<version>`, so its short name is the version.
    @Test func aVersionNamedInstallIsFoundByItsFolderOrCommand() {
        #expect(agent("2.1.331", "claude --resume"))
        #expect(agent("2.1.331", "/Users/me/.local/share/claude/versions/2.1.331"))
        #expect(!agent("2.1.331", "/Users/me/.local/share/other/versions/2.1.331"))
    }

    @Test func agentsRunByNodeOrPythonAreFoundByScript() {
        #expect(agent("node", "node /opt/homebrew/bin/gemini"))
        #expect(agent("node", "node /x/lib/node_modules/@google/gemini-cli/dist/index.js"))
        #expect(agent("node", "claude"))
        #expect(agent("node", "node /x/lib/node_modules/@github/copilot/index.js"))
        #expect(agent("Python", "/usr/bin/python3 /Users/me/.local/bin/aider --model x"))
    }

    @Test func backgroundServersAreNotAgentsAtWork() {
        #expect(!agent("codex", "codex app-server"))
        #expect(!agent("2.1.331", "claude mcp serve"))
        #expect(!agent("codex", "codex login"))
    }

    @Test func otherProgramsAreNotAgents() {
        #expect(!agent("Claude"))
        #expect(!agent("Claude Helper"))
        #expect(!agent("codex-code-mode-host"))
        #expect(!agent("node", "node /x/app-server-broker.mjs serve"))
        #expect(!agent("node", "npm exec @upstash/context7-mcp"))
        #expect(!agent("Python", "python3 -m http.server"))
    }

    @Test func everyToolHasAProductName() {
        for name in AIAgentProcesses.names {
            #expect(AIAgentProcesses.title(of: name) != name)
        }
        #expect(AIAgentProcesses.title(of: "cursor-agent") == "Cursor Agent")
    }

    @Test func theCommandLineIsReadOnlyForNamesThatNeedIt() {
        #expect(AIAgentProcesses.wantsWords("codex"))
        #expect(AIAgentProcesses.wantsWords("node"))
        #expect(AIAgentProcesses.wantsWords("2.1.331"))
        #expect(!AIAgentProcesses.wantsWords("Safari"))
    }
}
