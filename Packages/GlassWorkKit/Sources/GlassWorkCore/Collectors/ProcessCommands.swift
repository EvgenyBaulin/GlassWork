import Darwin

/// A running process as the triggers of Keep Awake see it: its short name and, for the few that need it, the words
/// of its command line.
public struct ProcessCommand: Sendable, Equatable {
    /// The kernel's short name (`proc_name`): the file that was started, cut to 32 characters.
    public var name: String
    /// The command line split into words; empty when it was not read or could not be.
    public var words: [String]

    public init(name: String, words: [String] = []) {
        self.name = name
        self.words = words
    }

    /// Programs that run a script named on their command line, so the script says what runs.
    static let interpreters: Set<String> = ["node", "nodejs", "deno", "ruby", "java", "Python"]

    static func isInterpreter(_ word: String) -> Bool {
        interpreters.contains(word) || word.hasPrefix("python")
    }

    /// A program installed under a folder per version, such as `…/versions/2.1.3`, has that version as its name.
    static func isVersion(_ word: String) -> Bool {
        word.first?.isNumber == true
    }

    /// The tool that runs, without its folder or a script extension, and the words after it.
    ///
    /// The tool is the first word that is not an interpreter, a version or a flag: `node /usr/local/bin/tsc -p .`
    /// runs `tsc` with `["-p", "."]`. Without a command line, the short name is the tool.
    public var tool: ProcessTool {
        guard !words.isEmpty else { return ProcessTool(name: name, path: name, arguments: []) }
        var index = 0
        while index < words.count {
            let word = words[index]
            let base = Self.baseName(word)
            if word.hasPrefix("-") {
                // `python -m aider`: the module is the tool.
                index += 1
                continue
            }
            if Self.isInterpreter(base) || Self.isVersion(base) {
                index += 1
                continue
            }
            return ProcessTool(name: base, path: word, arguments: Array(words[(index + 1)...]))
        }
        return ProcessTool(name: name, path: name, arguments: [])
    }

    /// `/opt/homebrew/bin/vite.js` → `vite`.
    static func baseName(_ word: String) -> String {
        let last = word.split(separator: "/").last.map(String.init) ?? word
        for suffix in [".js", ".mjs", ".cjs", ".py", ".ts", ".exe"] where last.hasSuffix(suffix) {
            return String(last.dropLast(suffix.count))
        }
        return last
    }
}

/// The program a command line runs, as `ProcessCommand.tool` finds it.
public struct ProcessTool: Sendable, Equatable {
    /// Without its folder or a script extension: `tsc` for `/x/bin/tsc.js`.
    public var name: String
    /// As written on the command line.
    public var path: String
    /// The words after it.
    public var arguments: [String]
}

/// Reads running processes in this process: no `ps` to start, so a scan every few seconds costs little. Command
/// lines are read only for the names that need one.
public enum ProcessCommands {
    public static func running(wantsWords: (String) -> Bool) -> [ProcessCommand] {
        let count = proc_listallpids(nil, 0)
        guard count > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(count) + 32)
        let filled = pids.withUnsafeMutableBytes { buffer in
            proc_listallpids(buffer.baseAddress, Int32(buffer.count))
        }
        guard filled > 0 else { return [] }
        var name = [CChar](repeating: 0, count: 64)
        var arguments = ArgumentBuffer()
        return pids.prefix(Int(filled)).compactMap { pid in
            guard pid > 0, proc_name(pid, &name, UInt32(name.count)) > 0 else { return nil }
            let short = String(cString: name)
            let words = wantsWords(short) ? arguments.words(of: pid) : []
            return ProcessCommand(name: short, words: words)
        }
    }

    /// The words of a `KERN_PROCARGS2` reply: a 32-bit argument count, the program's path, padding, then the
    /// arguments, each ending in a zero byte. A program that renamed itself (`npm run build`) may have written its
    /// whole title into the first argument, so every argument is split at spaces too.
    public static func words(fromProcargs bytes: [UInt8]) -> [String] {
        guard bytes.count > 4 else { return [] }
        let argc = bytes.prefix(4).withUnsafeBytes { Int($0.loadUnaligned(as: Int32.self)) }
        guard argc > 0 else { return [] }
        var index = 4
        // The program's path, then the zero bytes that pad it.
        while index < bytes.count, bytes[index] != 0 { index += 1 }
        while index < bytes.count, bytes[index] == 0 { index += 1 }
        var arguments: [String] = []
        while index < bytes.count, arguments.count < argc {
            let start = index
            while index < bytes.count, bytes[index] != 0 { index += 1 }
            arguments.append(String(decoding: bytes[start ..< index], as: UTF8.self))
            index += 1
        }
        return arguments.flatMap { $0.split(whereSeparator: \.isWhitespace).map(String.init) }
    }
}

/// One buffer for every command line in a scan, sized to the system's limit once.
private struct ArgumentBuffer {
    private var bytes: [UInt8] = []

    mutating func words(of pid: pid_t) -> [String] {
        if bytes.isEmpty {
            var limit: Int32 = 0
            var size = MemoryLayout<Int32>.size
            var request = [CTL_KERN, KERN_ARGMAX]
            guard sysctl(&request, 2, &limit, &size, nil, 0) == 0, limit > 0 else { return [] }
            bytes = [UInt8](repeating: 0, count: Int(limit))
        }
        var request = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = bytes.count
        let status = bytes.withUnsafeMutableBytes { sysctl(&request, 3, $0.baseAddress, &size, nil, 0) }
        // Processes of other users, and those that have just ended, cannot be read.
        guard status == 0, size > 0 else { return [] }
        return ProcessCommands.words(fromProcargs: Array(bytes.prefix(size)))
    }
}
