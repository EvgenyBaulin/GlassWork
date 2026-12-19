import Foundation
@testable import GlassWorkUI
import Testing

struct KeyboardSelectionTests {
    @Test func clampsAtBothEnds() {
        #expect(KeyboardSelection.moved(0, by: -1, count: 3) == 0)
        #expect(KeyboardSelection.moved(2, by: 1, count: 3) == 2)
        #expect(KeyboardSelection.moved(0, by: 1, count: 3) == 1)
        #expect(KeyboardSelection.moved(2, by: -1, count: 3) == 1)
    }

    @Test func emptyAndUnselectedLists() {
        #expect(KeyboardSelection.moved(nil, by: 1, count: 0) == nil)
        #expect(KeyboardSelection.clamped(3, count: 0) == nil)
        #expect(KeyboardSelection.moved(nil, by: 1, count: 3) == 0)
        #expect(KeyboardSelection.moved(nil, by: -1, count: 3) == 0)
        #expect(KeyboardSelection.moved(0, by: 1, count: 1) == 0)
    }

    @Test func shrinkingListClampsTheOldPosition() {
        #expect(KeyboardSelection.clamped(9, count: 2) == 1)
        #expect(KeyboardSelection.reconciled("c", old: ["a", "b", "c"], new: ["a", "b"]) == "b")
        #expect(KeyboardSelection.reconciled("b", old: ["a", "b", "c"], new: ["a", "c"]) == "c")
        #expect(KeyboardSelection.reconciled("a", old: ["a"], new: []) == nil)
    }

    @Test func updatesPreserveIdentityAndSelectNewResults() {
        #expect(KeyboardSelection.reconciled("b", old: ["a", "b"], new: ["b", "a"]) == "b")
        #expect(KeyboardSelection.reconciled("a", old: ["a"], new: ["x", "y"]) == "x")
        #expect(KeyboardSelection.reconciled(nil as String?, old: [], new: ["x"]) == nil)
    }

    @Test func gridUsesColumnStrideAndClampsPartialLastRow() {
        #expect(KeyboardSelection.moved(1, by: 4, count: 7) == 5)
        #expect(KeyboardSelection.moved(3, by: 4, count: 7) == 6)
        #expect(KeyboardSelection.moved(5, by: -4, count: 7) == 1)
    }

    @MainActor @Test func activationFollowsSelectionAndRefreshesItsAction() {
        let state = KeyboardNavigationState.selectingFirst()
        let first = KeyboardRowID(list: "test", value: "first")
        let second = KeyboardRowID(list: "test", value: "second")
        var activated: [Int] = []
        state.update([
            KeyboardRow(id: first, activate: { activated.append(1) }),
            KeyboardRow(id: second, activate: { activated.append(2) }),
        ])
        #expect(state.selection == first)
        #expect(state.move(1))
        #expect(state.activate())
        #expect(activated == [2])
        state.update([KeyboardRow(id: second, activate: { activated.append(3) })])
        #expect(state.selection == second)
        #expect(state.activate())
        #expect(activated == [2, 3])
        state.update([])
        #expect(state.selection == nil)
        #expect(!state.move(1))
        #expect(!state.activate())
    }
}

@MainActor
struct KeyboardNavigationInputTests {
    private func state() -> KeyboardNavigationState {
        let state = KeyboardNavigationState.selectingFirst()
        state.update((0 ..< 3).map { KeyboardRow(id: KeyboardRowID(list: "test", value: $0)) })
        return state
    }

    @Test func searchArrowsWorkWhileTextEditingKeepsHorizontalArrows() {
        let state = state()
        let input = KeyboardNavigationInput(navigation: state, horizontal: true, searchField: true)
        #expect(input.handle(.downward, editing: true))
        #expect(state.selection?.value == AnyHashable(1))
        #expect(!input.handle(.left, editing: true))
        #expect(!input.handle(.upward, editing: true, option: true))
        #expect(state.selection?.value == AnyHashable(1))
    }

    @Test func ordinaryTextFieldsKeepEditingAndReturn() {
        let state = state()
        var activated = false
        let id = KeyboardRowID(list: "test", value: 0)
        state.update([KeyboardRow(id: id, activate: { activated = true })])
        let input = KeyboardNavigationInput(navigation: state)
        #expect(!input.handle(.downward, editing: true))
        #expect(!input.handle(.activate, editing: true))
        #expect(!activated)
        #expect(input.handle(.activate, editing: false, option: true))
        #expect(activated)
    }

    @Test func escapeClosesEvenFromAnEmptySearch() {
        let state = KeyboardNavigationState.selectingFirst()
        var closed = false
        let input = KeyboardNavigationInput(navigation: state, searchField: true, onEscape: { closed = true })
        #expect(input.handle(.escape, editing: true))
        #expect(closed)
        #expect(!input.handle(.downward, editing: true))
        #expect(!input.handle(.activate, editing: true))
    }

    @Test func gridSubsectionsUseTheirOwnColumnCount() {
        let state = KeyboardNavigationState.selectingFirst()
        state.update((0 ..< 7).map { KeyboardRow(id: KeyboardRowID(list: "grid", value: $0), columns: 4) })
        let input = KeyboardNavigationInput(navigation: state)
        #expect(input.handle(.downward, editing: false))
        #expect(state.selection?.value == AnyHashable(4))
        #expect(input.handle(.upward, editing: false))
        #expect(state.selection?.value == AnyHashable(0))
    }

    @Test func keypadEnterAndUnknownKeys() {
        #expect(KeyboardNavigationKey(keyCode: 76) == .activate)
        #expect(KeyboardNavigationKey(keyCode: 36) == .activate)
        #expect(KeyboardNavigationKey(keyCode: 125) == .downward)
        #expect(KeyboardNavigationKey(keyCode: 126) == .upward)
        #expect(KeyboardNavigationKey(keyCode: 0) == nil)
    }
}

@MainActor
private extension KeyboardNavigationState {
    static func selectingFirst() -> KeyboardNavigationState {
        let state = KeyboardNavigationState()
        state.initialIndex = 0
        return state
    }
}
