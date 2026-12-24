import Foundation
@testable import GlassWorkCore
import Testing

struct HiddenBarOrderTests {
    private let hub = HiddenBarOrder.hubStart

    @Test func theRightOrderIsKept() {
        let positions = HiddenBarPositions(hub: hub, toggle: hub + 1, separator: hub + 2, alwaysHidden: 470)
        #expect(HiddenBarOrder.isValid(positions, hasAlwaysHidden: true))
        #expect(HiddenBarOrder.repaired(positions, hasAlwaysHidden: true) == positions)
    }

    /// Places below the lowest one macOS keeps in order (0, 1 and 2 from an earlier version) are repaired.
    @Test func lowPlacesAreRepaired() {
        let old = HiddenBarPositions(hub: 0, toggle: 1, separator: 2, alwaysHidden: 800)
        #expect(!HiddenBarOrder.isValid(old, hasAlwaysHidden: true))
        let fixed = HiddenBarOrder.repaired(old, hasAlwaysHidden: true)
        #expect(fixed == HiddenBarPositions(hub: hub, toggle: hub + 1, separator: hub + 2, alwaysHidden: 800))
        #expect(HiddenBarOrder.isValid(fixed, hasAlwaysHidden: true))
    }

    @Test func aFreshInstallGetsEverythingBesideTheIcon() {
        let fixed = HiddenBarOrder.repaired(HiddenBarPositions(), hasAlwaysHidden: false)
        #expect(fixed == HiddenBarPositions(hub: hub, toggle: hub + 1, separator: hub + 2))
    }

    @Test func aToggleLeftOfTheSeparatorIsSwapped() throws {
        let wrong = HiddenBarPositions(hub: hub, toggle: hub + 5, separator: hub + 3)
        let fixed = HiddenBarOrder.repaired(wrong, hasAlwaysHidden: false)
        #expect(HiddenBarOrder.isValid(fixed, hasAlwaysHidden: false))
        #expect(try #require(fixed.toggle) < #require(fixed.separator))
    }

    @Test func anAlwaysHiddenSeparatorRightOfTheSeparatorMovesLeftOfTheModules() {
        let wrong = HiddenBarPositions(hub: hub, toggle: hub + 1, separator: hub + 2, alwaysHidden: hub + 1.5)
        #expect(!HiddenBarOrder.isValid(wrong, hasAlwaysHidden: true))
        let fixed = HiddenBarOrder.repaired(wrong, hasAlwaysHidden: true)
        #expect(fixed.alwaysHidden == HiddenBarOrder.alwaysHiddenStart)
        #expect(HiddenBarOrder.alwaysHiddenStart > 440)
    }

    /// Without the section the always-hidden place does not matter.
    @Test func theAlwaysHiddenPlaceIsIgnoredWhenTheSectionIsOff() {
        let positions = HiddenBarPositions(hub: hub, toggle: hub + 1, separator: hub + 2, alwaysHidden: 0.5)
        #expect(HiddenBarOrder.isValid(positions, hasAlwaysHidden: false))
        #expect(HiddenBarOrder.repaired(positions, hasAlwaysHidden: false).alwaysHidden == positions.alwaysHidden)
    }

    @Test func aDraggedIconKeepsItsPlaceAndTheRestFollows() {
        let wrong = HiddenBarPositions(hub: 320, toggle: 1, separator: 2)
        let fixed = HiddenBarOrder.repaired(wrong, hasAlwaysHidden: false)
        #expect(fixed == HiddenBarPositions(hub: 320, toggle: 321, separator: 322))
    }

    @Test func tiesAreNotAnOrder() {
        let tied = HiddenBarPositions(hub: hub, toggle: hub + 1, separator: hub + 1)
        #expect(!HiddenBarOrder.isValid(tied, hasAlwaysHidden: false))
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

    @Test("Without a saved generation the names are those of the first one", arguments: [0, 1, 3, -4])
    func firstGeneration(saved: Int) {
        let names = HiddenBarItemNames(generation: saved)
        #expect(names.generation == HiddenBarItemNames.firstGeneration)
        #expect(names.toggle == "GlassWorkToggle3")
    }

    @Test("The next generation renames every item")
    func nextGeneration() {
        let old = HiddenBarItemNames(generation: 0)
        let new = HiddenBarItemNames(generation: old.generation + 1)
        #expect(new.hub == "GlassWorkHub4")
        #expect(new.toggle == "GlassWorkToggle4")
        #expect(new.separator == "GlassWorkSeparator4")
        #expect(new.alwaysHidden == "GlassWorkAlwaysHiddenSeparator4")
    }
}
