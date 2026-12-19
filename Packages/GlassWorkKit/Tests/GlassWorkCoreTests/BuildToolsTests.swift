@testable import GlassWorkCore
import Testing

struct ProcessCommandTests {
    /// A `KERN_PROCARGS2` reply: argument count, program path, padding, arguments, then the environment.
    private func procargs(path: String, _ arguments: [String]) -> [UInt8] {
        var bytes = withUnsafeBytes(of: Int32(arguments.count).littleEndian, Array.init)
        bytes += Array(path.utf8) + [0, 0, 0, 0]
        for argument in arguments {
            bytes += Array(argument.utf8) + [0]
        }
        bytes += Array("HOME=/Users/me".utf8) + [0]
        return bytes
    }

    @Test func theArgumentsComeAfterThePathAndStopBeforeTheEnvironment() {
        let bytes = procargs(path: "/opt/homebrew/bin/node", ["node", "/opt/homebrew/bin/tsc", "-p", "."])
        #expect(ProcessCommands.words(fromProcargs: bytes) == ["node", "/opt/homebrew/bin/tsc", "-p", "."])
    }

    @Test func aRenamedProcessIsSplitIntoWords() {
        let bytes = procargs(path: "/usr/local/bin/node", ["npm run build"])
        #expect(ProcessCommands.words(fromProcargs: bytes) == ["npm", "run", "build"])
    }

    @Test func aShortOrEmptyReplyGivesNothing() {
        #expect(ProcessCommands.words(fromProcargs: []).isEmpty)
        #expect(ProcessCommands.words(fromProcargs: [0, 0, 0, 0]).isEmpty)
    }

    @Test func theToolIsTheFirstWordThatIsNotAnInterpreterAVersionOrAFlag() {
        let tsc = ProcessCommand(name: "node", words: ["node", "--max-old-space-size", "4096", "/x/bin/tsc.js", "-p"])
        #expect(tsc.tool.name == "tsc")
        #expect(tsc.tool.arguments == ["-p"])
        let module = ProcessCommand(name: "Python", words: ["/usr/bin/python3", "-m", "aider", "--yes"])
        #expect(module.tool.name == "aider")
        let plain = ProcessCommand(name: "clang")
        #expect(plain.tool.name == "clang")
        #expect(plain.tool.arguments.isEmpty)
    }
}

struct BuildToolsTests {
    private func building(_ name: String, _ words: String = "") -> Bool {
        BuildTools.isBuilding(ProcessCommand(name: name, words: words.split(separator: " ").map(String.init)))
    }

    @Test func compilersLinkersAndDriversBuildByName() {
        for name in ["xcodebuild", "swift-build", "swift-frontend", "clang", "ld", "rustc", "make", "ninja", "bazel"] {
            #expect(building(name), "\(name)")
        }
    }

    @Test func everydayProgramsAreNotBuilds() {
        for name in [
            "node",
            "Xcode",
            "XCBBuildService",
            "SWBBuildService",
            "java",
            "Python",
            "zsh",
            "docker",
            "cargo",
        ] {
            #expect(!building(name), "\(name)")
        }
    }

    @Test func aPackageManagerBuildsOnlyWhenAskedTo() {
        #expect(building("node", "npm run build"))
        #expect(building("node", "/usr/local/bin/node /usr/local/lib/node_modules/npm/bin/npm-cli.js run build"))
        #expect(building("node", "node /opt/homebrew/bin/pnpm build:web"))
        #expect(building("bun", "bun run build"))
        #expect(!building("node", "npm exec chrome-devtools-mcp@latest --no-usage-statistics"))
        #expect(!building("node", "npm run dev"))
        #expect(!building("node", "node /x/node_modules/.bin/vite"))
        #expect(building("node", "node /x/node_modules/.bin/vite build"))
    }

    @Test func aBundlerInWatchModeIsNotABuild() {
        #expect(building("node", "node /x/node_modules/.bin/tsc -p ."))
        #expect(!building("node", "node /x/node_modules/.bin/tsc --watch"))
        #expect(building("node", "node /x/node_modules/.bin/webpack --mode production"))
        #expect(!building("node", "node /x/node_modules/.bin/webpack serve"))
    }

    @Test func cargoAndGoBuildWithTheirBuildCommands() {
        #expect(building("cargo", "/Users/me/.cargo/bin/cargo build --release"))
        #expect(building("cargo", "cargo +nightly test"))
        #expect(!building("cargo", "cargo run"))
        #expect(building("go", "go build ./..."))
        #expect(!building("go", "go run main.go"))
    }

    @Test func dockerBuildsOnlyWithBuild() {
        #expect(building("docker", "docker build -t app ."))
        #expect(building("docker", "docker buildx build ."))
        #expect(!building("docker", "docker compose up --build"))
        #expect(!building("docker", "docker ps"))
    }

    @Test func theGradleClientBuildsButTheDaemonDoesNot() {
        #expect(building("java", "java -cp /x/gradle-wrapper.jar org.gradle.wrapper.GradleWrapperMain assemble"))
        #expect(!building(
            "java",
            "java -cp /x/gradle-daemon.jar org.gradle.launcher.daemon.bootstrap.GradleDaemon 8.5"
        ))
    }

    @Test func onlyAFewNamesNeedTheirCommandLine() {
        #expect(BuildTools.wantsWords("node"))
        #expect(BuildTools.wantsWords("cargo"))
        #expect(BuildTools.wantsWords("java"))
        #expect(!BuildTools.wantsWords("clang"))
        #expect(!BuildTools.wantsWords("Safari"))
    }
}
