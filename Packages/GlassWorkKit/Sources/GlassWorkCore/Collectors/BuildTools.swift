import Foundation

/// Which running processes mean that something is being built. Only names that do nothing but build count on their
/// own; a tool that also serves or watches counts only with a word that says it builds, so a dev server left open
/// does not keep the Mac awake.
public enum BuildTools {
    /// Compilers, linkers and build drivers: their presence alone means a build.
    static let builders: Set<String> = [
        "xcodebuild", "swift-build", "swift-frontend", "swiftc", "clang", "clang++", "ld", "ld64",
        "rustc", "make", "gmake", "ninja", "cmake", "bazel", "bazelisk",
    ]
    /// One-shot compilers and bundlers that also have a watch mode, which is not a build.
    static let unlessWatching: Set<String> = ["tsc", "webpack", "rollup", "esbuild"]
    static let watchWords: Set<String> = ["--watch", "-w", "watch", "serve", "dev"]
    /// Tools that build only when asked to, with `build` among their words: `npm run build`, `docker build`.
    static let withBuildWord: Set<String> = [
        "npm", "npm-cli", "npx", "npx-cli", "pnpm", "yarn", "bun", "turbo", "nx", "vite", "next", "docker",
    ]
    /// Tools whose first word picks what they do.
    static let subcommands: [String: Set<String>] = [
        "cargo": ["build", "b", "check", "c", "test", "t", "bench", "install", "clippy", "doc", "rustc"],
        "go": ["build", "install", "test", "vet"],
    ]
    /// The Gradle client runs as `java` for as long as its build; the daemon stays after it, so it does not count.
    static let gradleClients: Set<String> = ["org.gradle.wrapper.GradleWrapperMain", "org.gradle.launcher.GradleMain"]

    /// The short names whose command line has to be read to tell.
    public static func wantsWords(_ name: String) -> Bool {
        ProcessCommand.isInterpreter(name) || withBuildWord.contains(name) || subcommands[name] != nil
    }

    public static func isBuilding(_ process: ProcessCommand) -> Bool {
        if builders.contains(process.name) {
            return true
        }
        if process.name == "java" {
            return process.words.contains(where: gradleClients.contains)
        }
        let tool = process.tool
        if builders.contains(tool.name) {
            return true
        }
        if unlessWatching.contains(tool.name) {
            return tool.arguments.allSatisfy { !watchWords.contains($0) }
        }
        if withBuildWord.contains(tool.name) {
            return tool.arguments.contains { $0 == "build" || $0.hasPrefix("build:") }
        }
        if let commands = subcommands[tool.name],
           let first = tool.arguments.first(where: { !$0.hasPrefix("-") && !$0.hasPrefix("+") })
        {
            return commands.contains(first)
        }
        return false
    }

    public static func isBuilding(_ processes: [ProcessCommand], ignoring: Set<BuildToolGroup> = []) -> Bool {
        processes.contains { isBuilding($0) && !ignoring.contains(BuildToolGroup(of: $0)) }
    }
}

/// Build tools the user can leave out together.
public enum BuildToolGroup: String, CaseIterable, Sendable {
    case apple, rust, javascript, other

    private static let appleTools: Set<String> = [
        "xcodebuild", "swift-build", "swift-frontend", "swiftc", "clang", "clang++", "ld", "ld64",
    ]
    private static let rustTools: Set<String> = ["cargo", "rustc"]
    private static let javascriptTools = BuildTools.unlessWatching
        .union(BuildTools.withBuildWord.subtracting(["docker"]))

    public init(of process: ProcessCommand) {
        let names = [process.name, process.tool.name]
        self = names.contains(where: Self.appleTools.contains) ? .apple
            : names.contains(where: Self.rustTools.contains) ? .rust
            : names.contains(where: Self.javascriptTools.contains) ? .javascript
            : .other
    }
}
