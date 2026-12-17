import Foundation
@testable import GlassWorkCore
import Testing

struct SettingsSearchEdgeTests {
    @Test func normalizationFoldsComposedAccentsAndUnicodeWhitespace() {
        #expect(SettingsSearch.normalized("\u{00A0}CAFÉ\n") == "cafe")
        #expect(SettingsSearch.normalized("cafe\u{301}") == "cafe")
        #expect(SettingsSearch.normalized("ЁЖ") == "еж")
        #expect(SettingsSearch.normalized(" \n\t ").isEmpty)
        #expect(SettingsSearch.normalized("two  words") == "two  words")
    }

    @Test func titleAndKeywordRanksKeepStableOrder() {
        let settings = [
            SearchableSetting(id: "keywordInside", english: "Other", russian: "", keywords: ["pretarget"]),
            SearchableSetting(id: "keywordPrefix", english: "Other", russian: "", keywords: ["targeted"]),
            SearchableSetting(id: "inside", english: "Pretarget", russian: ""),
            SearchableSetting(id: "word", english: "A-target", russian: ""),
            SearchableSetting(id: "prefixA", english: "Target A", russian: ""),
            SearchableSetting(id: "prefixB", english: "Target B", russian: ""),
        ]
        let matches = SettingsSearch.matches("target", in: settings)
        #expect(matches.map(\.setting.id) == [
            "prefixA", "prefixB", "word", "inside", "keywordPrefix", "keywordInside",
        ])
        #expect(matches.suffix(2).map(\.matchedWord) == ["targeted", "pretarget"])
    }

    @Test func resultLimitAppliesAfterRanking() {
        let settings = (0 ..< 40).map {
            SearchableSetting(id: "\($0)", english: "A match \($0)", russian: "")
        } + [SearchableSetting(id: "best", english: "Match", russian: "")]
        let matches = SettingsSearch.matches("match", in: settings)
        #expect(matches.count == 30)
        #expect(matches.first?.setting.id == "best")
        #expect(matches.last?.setting.id == "28")
        #expect(SettingsSearch.matches("absent", in: settings).isEmpty)
        #expect(SettingsSearch.matches("match", in: []).isEmpty)
    }
}
