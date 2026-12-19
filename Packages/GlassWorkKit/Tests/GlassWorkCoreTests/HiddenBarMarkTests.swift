@testable import GlassWorkCore
import Testing

struct HiddenBarMarkTests {
    private static let phases: [HiddenBarPhase] = [.collapsed, .revealed, .revealedAll]

    /// The always-hidden separator is a boundary, never a control: no mark in any state.
    @Test(arguments: phases, [true, false])
    func alwaysHiddenSeparatorNeverDrawsAMark(phase: HiddenBarPhase, systemDrawsMark: Bool) {
        #expect(HiddenBarMark.symbol(for: .alwaysHidden, phase: phase, systemDrawsMark: systemDrawsMark) == nil)
    }

    /// Expanded, with or without the always-hidden items, the hiding separator is the one mark that collapses.
    @Test(arguments: [HiddenBarPhase.revealed, .revealedAll], [true, false])
    func hiddenSeparatorDrawsTheCollapseArrowWhenExpanded(phase: HiddenBarPhase, systemDrawsMark: Bool) {
        #expect(HiddenBarMark.symbol(for: .hidden, phase: phase, systemDrawsMark: systemDrawsMark) == "chevron.right.2")
    }

    @Test func hiddenSeparatorCollapsedDefersToTheSystemMark() {
        #expect(HiddenBarMark.symbol(for: .hidden, phase: .collapsed, systemDrawsMark: true) == nil)
        #expect(HiddenBarMark.symbol(for: .hidden, phase: .collapsed, systemDrawsMark: false) == "chevron.left.2")
    }

    /// At most one separator draws a mark in any state.
    @Test(arguments: phases, [true, false])
    func atMostOneSeparatorDrawsAMark(phase: HiddenBarPhase, systemDrawsMark: Bool) {
        let marks = [HiddenBarMark.Separator.hidden, .alwaysHidden].compactMap {
            HiddenBarMark.symbol(for: $0, phase: phase, systemDrawsMark: systemDrawsMark)
        }
        #expect(marks.count <= 1)
    }

    @Test func openShowsTheArrowThatHides() {
        #expect(HiddenBarMark.symbol(isCollapsed: false, systemDrawsMark: true) == "chevron.right.2")
        #expect(HiddenBarMark.symbol(isCollapsed: false, systemDrawsMark: false) == "chevron.right.2")
    }

    /// Collapsed on macOS 27 the menu bar's own double chevron shows the items: a second arrow would only confuse.
    @Test func collapsedLeavesTheMarkToTheMenuBar() {
        #expect(HiddenBarMark.symbol(isCollapsed: true, systemDrawsMark: true) == nil)
    }

    /// Before macOS 27 the menu bar draws no such mark, so the separator keeps the double chevron.
    @Test func collapsedKeepsItsArrowWithoutTheSystemMark() {
        #expect(HiddenBarMark.symbol(isCollapsed: true, systemDrawsMark: false) == "chevron.left.2")
    }
}
