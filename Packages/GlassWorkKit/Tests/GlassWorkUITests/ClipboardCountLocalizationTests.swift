import Foundation
import Testing

struct ClipboardCountLocalizationTests {
    @Test func russianWordAndLineForms() throws {
        let url = URL(filePath: #filePath)
            .deletingLastPathComponent()
            .appending(path: "../../Sources/GlassWorkUI/Resources/Localizable.xcstrings")
        let root = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let strings = try #require(root["strings"] as? [String: Any])
        for (key, one, few, many) in [
            ("%lld words", "%lld слово", "%lld слова", "%lld слов"),
            ("%lld lines", "%lld строка", "%lld строки", "%lld строк"),
        ] {
            let entry = try #require(strings[key] as? [String: Any])
            let localizations = try #require(entry["localizations"] as? [String: Any])
            let russian = try #require(localizations["ru"] as? [String: Any])
            let variations = try #require(russian["variations"] as? [String: Any])
            let plural = try #require(variations["plural"] as? [String: [String: [String: String]]])
            #expect(plural["one"]?["stringUnit"]?["value"] == one)
            #expect(plural["few"]?["stringUnit"]?["value"] == few)
            #expect(plural["many"]?["stringUnit"]?["value"] == many)
            #expect(plural["other"]?["stringUnit"]?["value"] == many)
        }
        for (key, expected) in [("1 word", "1 слово"), ("1 line", "1 строка")] {
            let entry = try #require(strings[key] as? [String: Any])
            let localizations = try #require(entry["localizations"] as? [String: Any])
            let russian = try #require(localizations["ru"] as? [String: Any])
            let unit = try #require(russian["stringUnit"] as? [String: String])
            #expect(unit["value"] == expected)
        }
    }
}
