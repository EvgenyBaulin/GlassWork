import Foundation
@testable import GlassWorkCore
import Testing

struct UsagePresentationTests {
    @Test func orderWindowAndDisabledTool() throws {
        let now = Date.now
        let windows = [
            AIWindow(kind: .fiveHour, used: 0.3, resetsAt: nil),
            AIWindow(kind: .week, used: 0.6, resetsAt: nil),
        ]
        let reading = AIUsageReading(
            tools: [.init(tool: .claudeCode, windows: windows), .init(tool: .codex, windows: windows)],
            readAt: now
        )
        let presentation = AIUsagePresentation(options: ["toolOrder": "codex\nclaudeCode", "widgetWindow": "week"])
        #expect(reading.presenting(presentation).widgetTools.map(\.tool) == [.codex, .claudeCode])
        #expect(reading.presenting(presentation).widgetTools.allSatisfy { $0.windows.map(\.kind) == [.week] })
        #expect(reading.excluding([.codex]).presenting(presentation).widgetTools.map(\.tool) == [.claudeCode])
        let old = try JSONDecoder().decode(AIUsageReading.self, from: JSONEncoder().encode(reading))
        #expect(old.presentation == nil)
        #expect(old.widgetTools.first?.windows == windows)
        var snapshot = WidgetSnapshot(date: now)
        snapshot.aiUsage = reading
        var first = WidgetInstanceSelection(), second = WidgetInstanceSelection()
        first.usageToolIDs = ["codex"]
        first.usageWindow = "week"
        second.usageToolIDs = ["claudeCode"]
        #expect(first.project(snapshot, at: now).aiUsage?.widgetTools.first?.tool == .codex)
        #expect(second.project(snapshot, at: now).aiUsage?.widgetTools.first?.tool == .claudeCode)
        #expect(snapshot.aiUsage?.tools.count == 2)
    }

    @Test func resetSaveReload() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let file = SettingsFile(url: url)
        var settings = AppSettings()
        settings.update(.aiUsage) { $0.options = ["toolOrder": "codex", "widgetWindow": "week", "future": "keep"] }
        try file.save(settings)
        settings.update(.aiUsage) { $0.options = AIUsagePresentation.resetting($0.options) }
        try file.save(settings)
        let saved = try file.load()
        let loaded = try #require(saved)
        #expect(loaded.module(.aiUsage)?.options == ["future": "keep"])
        #expect(DeveloperOptions(settings: loaded).usagePresentation == AIUsagePresentation())
        let partial = try JSONDecoder().decode(AIUsagePresentation.self, from: Data("{}".utf8))
        #expect(partial == AIUsagePresentation())
    }
}
