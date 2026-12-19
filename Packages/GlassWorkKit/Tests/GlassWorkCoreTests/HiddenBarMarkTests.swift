@testable import GlassWorkCore
import Testing

struct HiddenBarMarkTests {
    @Test func openShowsTheArrowThatHides() {
        #expect(HiddenBarMark.symbol(isCollapsed: false, systemDrawsMark: true) == "chevron.right.2")
        #expect(HiddenBarMark.symbol(isCollapsed: false, systemDrawsMark: false) == "chevron.right.2")
    }

    /// Collapsed, the arrow opens the Hidden Bar; a single chevron tells it apart from the menu bar's own mark.
    @Test func collapsedKeepsAnArrowForTheHiddenBar() {
        #expect(HiddenBarMark.symbol(isCollapsed: true, systemDrawsMark: true) == "chevron.left")
    }

    /// Before macOS 27 the menu bar draws no such mark, so the separator keeps the double chevron.
    @Test func collapsedKeepsItsArrowWithoutTheSystemMark() {
        #expect(HiddenBarMark.symbol(isCollapsed: true, systemDrawsMark: false) == "chevron.left.2")
    }
}
