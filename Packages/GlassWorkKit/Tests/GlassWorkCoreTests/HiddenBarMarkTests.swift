@testable import GlassWorkCore
import Testing

struct HiddenBarMarkTests {
    @Test func openShowsTheArrowThatHides() {
        #expect(HiddenBarMark.symbol(isCollapsed: false) == "chevron.right.2")
    }

    /// The menu bar's own mark shows what it left out; a second arrow would only confuse.
    @Test func collapsedLeavesTheArrowToTheSystem() {
        #expect(HiddenBarMark.symbol(isCollapsed: true) == nil)
    }
}
