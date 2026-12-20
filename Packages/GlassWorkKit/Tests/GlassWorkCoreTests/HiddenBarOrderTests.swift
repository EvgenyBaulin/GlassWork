import Foundation
@testable import GlassWorkCore
import Testing

struct HiddenBarOrderTests {
    @Test func theRightOrderIsKept() {
        let positions = HiddenBarPositions(hub: 0, toggle: 1, separator: 2, alwaysHidden: 800)
        #expect(HiddenBarOrder.isValid(positions, hasAlwaysHidden: true))
        #expect(HiddenBarOrder.repaired(positions, hasAlwaysHidden: true) == positions)
    }

    /// Settings from before the toggle existed: the separator sat right next to the icon.
    @Test func anOldInstallGetsAToggleBetweenTheIconAndTheSeparator() {
        let old = HiddenBarPositions(hub: 0, separator: 1, alwaysHidden: 800)
        let fixed = HiddenBarOrder.repaired(old, hasAlwaysHidden: true)
        #expect(fixed == HiddenBarPositions(hub: 0, toggle: 1, separator: 2, alwaysHidden: 800))
        #expect(HiddenBarOrder.isValid(fixed, hasAlwaysHidden: true))
    }

    @Test func aFreshInstallGetsEverythingBesideTheIcon() {
        let fixed = HiddenBarOrder.repaired(HiddenBarPositions(), hasAlwaysHidden: false)
        #expect(fixed == HiddenBarPositions(hub: 0, toggle: 1, separator: 2))
    }

    @Test func aToggleLeftOfTheSeparatorIsSwapped() throws {
        let wrong = HiddenBarPositions(hub: 0, toggle: 5, separator: 3)
        let fixed = HiddenBarOrder.repaired(wrong, hasAlwaysHidden: false)
        #expect(HiddenBarOrder.isValid(fixed, hasAlwaysHidden: false))
        #expect(try #require(fixed.toggle) < #require(fixed.separator))
    }

    @Test func anAlwaysHiddenSeparatorRightOfTheSeparatorMovesFarLeft() {
        let wrong = HiddenBarPositions(hub: 0, toggle: 1, separator: 2, alwaysHidden: 1.5)
        #expect(!HiddenBarOrder.isValid(wrong, hasAlwaysHidden: true))
        let fixed = HiddenBarOrder.repaired(wrong, hasAlwaysHidden: true)
        #expect(fixed.alwaysHidden == HiddenBarOrder.alwaysHiddenStart)
    }

    /// Without the section the always-hidden place does not matter.
    @Test func theAlwaysHiddenPlaceIsIgnoredWhenTheSectionIsOff() {
        let positions = HiddenBarPositions(hub: 0, toggle: 1, separator: 2, alwaysHidden: 0.5)
        #expect(HiddenBarOrder.isValid(positions, hasAlwaysHidden: false))
        #expect(HiddenBarOrder.repaired(positions, hasAlwaysHidden: false).alwaysHidden == positions.alwaysHidden)
    }

    @Test func aDraggedIconKeepsItsPlaceAndTheRestFollows() {
        let wrong = HiddenBarPositions(hub: 120, toggle: 1, separator: 2)
        let fixed = HiddenBarOrder.repaired(wrong, hasAlwaysHidden: false)
        #expect(fixed == HiddenBarPositions(hub: 120, toggle: 121, separator: 122))
    }

    @Test func tiesAreNotAnOrder() {
        #expect(!HiddenBarOrder.isValid(HiddenBarPositions(hub: 0, toggle: 1, separator: 1), hasAlwaysHidden: false))
    }

    // MARK: Windows on screen

    private func inOrder(hub: CGFloat? = 1900, always: CGFloat? = 100) -> Bool {
        HiddenBarOrder.isInOrder(
            hubMinX: hub,
            toggle: 1860 ... 1884,
            separator: 1300 ... 1860,
            alwaysHiddenMaxX: always
        )
    }

    @Test func windowsInOrderPass() {
        #expect(inOrder())
        #expect(inOrder(hub: nil, always: nil))
    }

    @Test func aToggleDraggedLeftOfTheSeparatorFails() {
        #expect(!HiddenBarOrder.isInOrder(
            hubMinX: 1900, toggle: 1400 ... 1424, separator: 1300 ... 1860, alwaysHiddenMaxX: nil
        ))
    }

    @Test func aToggleDraggedRightOfTheIconFails() {
        #expect(!inOrder(hub: 1700))
    }

    @Test func anAlwaysHiddenSeparatorRightOfTheSeparatorFails() {
        #expect(!inOrder(always: 1500))
    }
}
