@testable import GlassWorkCore
import Testing

struct HiddenBarMarkTests {
    @Test func openShowsTheArrowThatHides() {
        #expect(HiddenBarMark.symbol(isCollapsed: false, systemDrawsMark: true) == "chevron.right.2")
        #expect(HiddenBarMark.symbol(isCollapsed: false, systemDrawsMark: false) == "chevron.right.2")
    }

    /// The menu bar's own mark shows what it left out; a second arrow would only confuse.
    @Test func collapsedLeavesTheArrowToTheSystem() {
        #expect(HiddenBarMark.symbol(isCollapsed: true, systemDrawsMark: true) == nil)
    }

    /// Before macOS 27 the menu bar draws no such mark, so the separator keeps the way back.
    @Test func collapsedKeepsItsArrowWithoutTheSystemMark() {
        #expect(HiddenBarMark.symbol(isCollapsed: true, systemDrawsMark: false) == "chevron.left.2")
    }
}
