import Foundation
import Testing

struct ActionKeyLocalizationTests {
    private func russian(_ key: String) throws -> String? {
        let url = URL(filePath: #filePath)
            .deletingLastPathComponent()
            .appending(path: "../../Sources/GlassWorkUI/Resources/Localizable.xcstrings")
        let root = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let strings = try #require(root["strings"] as? [String: Any])
        let entry = strings[key] as? [String: Any]
        let localized = (entry?["localizations"] as? [String: Any])?["ru"] as? [String: Any]
        return (localized?["stringUnit"] as? [String: String])?["value"]
    }

    @Test func weatherClearIsNotTheShelfAction() throws {
        #expect(try russian("Clear") == "Ясно")
        #expect(try russian("Clear shelf") == "Очистить полку")
    }

    @Test func buttonsUseVerbsAndStatesKeepTheirNouns() throws {
        #expect(try russian("Pause") == "Приостановить")
        #expect(try russian("Stop") == "Остановить")
        #expect(try russian("Paused") == "Пауза")
    }

    @Test func formerlyUntranslatedStringsHaveRussian() throws {
        #expect(try russian("Read-only") == "Только чтение")
        #expect(try russian("How hidden icons open, and when an icon shows by itself.") != nil)
    }
}
