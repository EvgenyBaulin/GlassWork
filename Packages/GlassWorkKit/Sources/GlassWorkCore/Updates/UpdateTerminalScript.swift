import Foundation

public struct UpdateTerminalLabels: Sendable {
    public let summary: String
    public let success: String
    public let failure: String

    public init(summary: String = "Update summary", success: String = "Updated", failure: String = "Update failed") {
        self.summary = summary
        self.success = success
        self.failure = failure
    }
}

public extension UpdateAction {
    var isBackgroundCommand: Bool {
        guard case let .command(argv, needsTerminal) = self, let executable = argv.first,
              !executable.isEmpty else { return false }
        return !needsTerminal && URL(filePath: executable).lastPathComponent != "sudo"
    }

    static func terminalScript(argv: [String]) -> String {
        terminalScript(commands: [argv])
    }

    /// Each argument is one shell word, including quotes, newlines and shell substitutions in names.
    static func terminalScript(
        commands: [[String]], names: [String] = [], labels: UpdateTerminalLabels = UpdateTerminalLabels(),
        keepCredentials: Bool = false
    ) -> String {
        let commands = commands.filter { !$0.isEmpty }
        let needsPassword = commands.contains { argv in
            argv.first.map { URL(filePath: $0).lastPathComponent == "sudo" } ?? false
        }
        var script = """
        #!/bin/zsh
        unsetopt ERR_EXIT ERR_RETURN
        typeset -i succeeded=0 failed=0 result=0
        typeset -a summary
        typeset script_file=$0
        trap '/bin/rm -f -- "$0"; /bin/rmdir -- "${0:h}" 2>/dev/null' EXIT

        """
        // Authentication and its refresh run only inside Terminal, for the lifetime of this script.
        if needsPassword || keepCredentials { script += "/usr/bin/sudo -v || exit $?\n" }
        if keepCredentials { script += credentialKeeperScript }
        for (index, argv) in commands.enumerated() {
            let name = shellWord(names.indices.contains(index) ? names[index] : argv.joined(separator: " "))
            script += "\nprint -r -- \(name)\n"
            script += "if " + argv.map(shellWord).joined(separator: " ") + "; then\n"
            script += "  (( succeeded += 1 ))\n  summary+=(\(shellWord(labels.success + ": "))\(name))\n"
            script += "else\n  result=$?\n  (( failed += 1 ))\n"
            script += "  summary+=(\(shellWord(labels.failure))\" ($result): \"\(name))\nfi\n"
        }
        script += "\nprint -r -- \(shellWord(labels.summary))\n"
        script += "print -r -- \(shellWord(labels.success))\": $succeeded; \"\(shellWord(labels.failure))\": $failed\"\n"
        script += "printf '%s\\n' \"${summary[@]}\"\n(( failed == 0 ))\n"
        return script
    }

    private static func shellWord(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private static var credentialKeeperScript: String {
        """
        (
          while /bin/kill -0 $$ 2>/dev/null; do
            /usr/bin/sudo -n -v 2>/dev/null
            /bin/sleep 30
          done
        ) &
        credential_keeper=$!
        cleanup_credentials() {
          /bin/kill "$credential_keeper" 2>/dev/null
          /bin/rm -f -- "$script_file"
          /bin/rmdir -- "${script_file:h}" 2>/dev/null
        }
        trap cleanup_credentials EXIT

        """
    }
}
