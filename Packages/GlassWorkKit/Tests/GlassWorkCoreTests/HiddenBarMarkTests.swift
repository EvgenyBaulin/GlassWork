@testable import GlassWorkCore
import Testing

struct HiddenBarMarkTests {
    /// Hidden items: the arrow points the way back, to the right. Shown: left, the way they go.
    @Test func theArrowFollowsTheState() {
        #expect(HiddenBarMark.symbol(isCollapsed: true) == "chevron.right")
        #expect(HiddenBarMark.symbol(isCollapsed: false) == "chevron.left")
    }

    /// The toggle always has a mark, in every phase of the machine, on every macOS version.
    @Test(arguments: [HiddenBarPhase.collapsed, .revealed, .revealedAll])
    func everyPhaseHasAMark(phase: HiddenBarPhase) {
        #expect(!HiddenBarMark.symbol(isCollapsed: phase == .collapsed).isEmpty)
    }

    @Test func theCountShowsOnlyWhileItemsAreHidden() {
        #expect(HiddenBarMark.count(3, isCollapsed: true) == "+3")
        #expect(HiddenBarMark.count(3, isCollapsed: false) == nil)
        #expect(HiddenBarMark.count(0, isCollapsed: true) == nil)
        #expect(HiddenBarMark.count(nil, isCollapsed: true) == nil)
        #expect(HiddenBarMark.count(250, isCollapsed: true) == "+99")
    }
}
