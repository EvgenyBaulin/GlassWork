@testable import GlassWorkUI
import Testing

@MainActor
struct TopAppsTileColourTests {
    @Test func sameNameAlwaysGivesSameTile() {
        #expect(AppRankRows.tileIndex(for: "Safari") == AppRankRows.tileIndex(for: "Safari"))
        // FNV-1a is fixed, so the value must not change between runs or releases.
        #expect(AppRankRows.tileIndex(for: "a") == 5)
    }

    @Test func tilesStayInsideThePalette() {
        for name in ["", "Xcode", "Music", "Terminal", "Помощник", "a", "Slack Helper (Renderer)"] {
            let index = AppRankRows.tileIndex(for: name)
            #expect((0 ..< 7).contains(index))
        }
    }

    @Test func differentNamesSpreadOverSeveralTiles() {
        let names = ["Xcode", "Safari", "Figma", "Slack", "Music", "Notes", "Terminal", "Mail", "Maps", "Photos"]
        #expect(Set(names.map(AppRankRows.tileIndex(for:))).count >= 4)
    }
}
