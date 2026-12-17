import Foundation
@testable import GlassWorkCore
import Testing

struct AIUsageWidgetChoiceTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func tool(_ tool: AITool, used: Double = 0.4) -> AIToolUsage {
        AIToolUsage(tool: tool, windows: [AIWindow(kind: .fiveHour, used: used, resetsAt: nil)])
    }

    private var reading: AIUsageReading {
        AIUsageReading(tools: [tool(.claudeCode), tool(.codex), AIToolUsage(tool: .geminiCLI)], readAt: now)
    }

    @Test func withoutAChoiceTheFirstToolLeads() {
        #expect(reading.widgetTools.map(\.tool) == [.claudeCode, .codex])
        #expect(reading.unavailableWidgetTool == nil)
    }

    @Test func aChosenToolLeadsAndTheRestKeepTheirOrder() {
        let chosen = reading.choosingWidgetTool(.codex)

        #expect(chosen.widgetTools.map(\.tool) == [.codex, .claudeCode])
        #expect(chosen.unavailableWidgetTool == nil)
    }

    @Test func aToolThatIsNotSignedInIsUnavailable() {
        let chosen = reading.choosingWidgetTool(.geminiCLI)

        #expect(chosen.unavailableWidgetTool == .geminiCLI)
        #expect(chosen.widgetTools.map(\.tool) == [.claudeCode, .codex])
    }

    @Test func aToolThatIsNotFoundOrSwitchedOffIsUnavailable() {
        #expect(reading.choosingWidgetTool(.droid).unavailableWidgetTool == .droid)
        let off = reading.excluding([.codex]).choosingWidgetTool(.codex)
        #expect(off.unavailableWidgetTool == .codex)
        #expect(off.status(of: .codex) == .switchedOff)
    }

    @Test func theChoiceSurvivesTheReadingsOtherTransformsAndTheSnapshot() throws {
        let chosen = reading.warning(at: 0.8).choosingWidgetTool(.codex)

        #expect(chosen.excluding([.droid]).widgetTool == .codex)
        #expect(chosen.shown.widgetTool == .codex)
        #expect(chosen.only(.codex).widgetTool == .codex)
        #expect(chosen.keepingKnown(from: reading).widgetTool == .codex)
        let decoded = try JSONDecoder().decode(AIUsageReading.self, from: JSONEncoder().encode(chosen))
        #expect(decoded.widgetTool == .codex)
    }

    @Test func aSnapshotWithoutAChoiceStillDecodes() throws {
        let json = #"{"tools":[],"readAt":0}"#
        let decoded = try JSONDecoder().decode(AIUsageReading.self, from: Data(json.utf8))

        #expect(decoded.widgetTool == nil)
    }

    @Test func theChoiceIsReadFromTheModuleOptions() {
        #expect(AIUsageOption.chosenWidgetTool([:]) == nil)
        #expect(AIUsageOption.chosenWidgetTool([AIUsageOption.widgetTool: AIUsageOption.firstTool]) == nil)
        #expect(AIUsageOption.chosenWidgetTool([AIUsageOption.widgetTool: AITool.droid.rawValue]) == .droid)
        var settings = AppSettings()
        settings.update(.aiUsage) { $0.options[AIUsageOption.widgetTool] = AITool.codex.rawValue }
        #expect(DeveloperOptions(settings: settings).aiWidgetTool == .codex)
    }
}

struct AIUsageSourceFolderTests {
    private func folder(_ files: [String: String]) throws -> URL {
        let root = FileManager.default.temporaryDirectory.appending(path: "GlassWorkAI-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        for (path, text) in files {
            let url = root.appending(path: path)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try text.write(to: url, atomically: true, encoding: .utf8)
        }
        return root
    }

    private func collector(home: URL, source: String?) -> AIUsageCollector {
        AIUsageCollector(
            runner: FakeRunner { _, _ in ProcessOutput(status: 1, stdout: "", stderr: "") },
            home: home.path,
            sourceFolder: source
        ) { _ in nil }
    }

    private let usage = """
    {"five_hour":{"used_percentage":43,"resets_at":1793751600},"updated_at":1793749122}
    """

    @Test func theChosenFolderIsSearchedWhenTheHomeHasNothing() async throws {
        let home = try folder([:])
        let source = try folder([".claude/usage-latest.json": usage])
        defer { for url in [home, source] { try? FileManager.default.removeItem(at: url) } }

        #expect(await collector(home: home, source: nil).read().tools.isEmpty)
        let tools = await collector(home: home, source: source.path).read().tools

        #expect(tools.map(\.tool) == [.claudeCode])
        #expect(tools.first?.windows.first?.used == 0.43)
    }

    @Test func pickingTheToolsOwnFolderMeansItsParent() async throws {
        let home = try folder([:])
        let source = try folder([".claude/usage-latest.json": usage])
        defer { for url in [home, source] { try? FileManager.default.removeItem(at: url) } }

        let tools = await collector(home: home, source: source.appending(path: ".claude").path).read().tools

        #expect(tools.map(\.tool) == [.claudeCode])
    }

    @Test func theHomeFolderWinsOverTheChosenOne() async throws {
        let home = try folder([".claude/usage-latest.json": usage.replacingOccurrences(of: "43", with: "10")])
        let source = try folder([".claude/usage-latest.json": usage])
        defer { for url in [home, source] { try? FileManager.default.removeItem(at: url) } }

        let tools = await collector(home: home, source: source.path).read().tools

        #expect(tools.count == 1)
        #expect(tools.first?.windows.first?.used == 0.10)
    }

    @Test func aMissingChosenFolderChangesNothing() async throws {
        let home = try folder([:])
        defer { try? FileManager.default.removeItem(at: home) }

        #expect(await collector(home: home, source: "/nonexistent-glasswork-folder").read().tools.isEmpty)
    }

    @Test func theChoiceIsReadFromTheModuleOptions() {
        #expect(AIUsageOption.chosenSourceFolder([:]) == nil)
        #expect(AIUsageOption.chosenSourceFolder([AIUsageOption.sourceFolder: ""]) == nil)
        var settings = AppSettings()
        settings.update(.aiUsage) { $0.options[AIUsageOption.sourceFolder] = "/Volumes/Backup" }
        #expect(DeveloperOptions(settings: settings).aiSourceFolder == "/Volumes/Backup")
    }
}
