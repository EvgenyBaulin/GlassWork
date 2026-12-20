import Foundation
@testable import GlassWorkCore
@testable import GlassWorkUI
import Observation
import Synchronization
import Testing

@MainActor
struct ScrollSelectionTests {
    private func id(_ value: Int) -> KeyboardRowID { KeyboardRowID(list: "test", value: value) }

    @Test func hoveringDoesNotRequestScrollingButEveryArrowDoes() {
        let state = KeyboardNavigationState()
        state.update((0 ..< 500).map { KeyboardRow(id: id($0)) })
        for index in 0 ..< 100 { state.selection = id(index) }
        #expect(state.scrollRevision == 0)
        #expect(state.move(1))
        #expect(state.selection == id(100))
        #expect(state.scrollRevision == 1)
        state.selection = id(499)
        #expect(state.move(1))
        #expect(state.selection == id(499))
        #expect(state.scrollRevision == 2)
    }

    @Test func initialAndReconciledSelectionsRemainVisible() {
        let state = KeyboardNavigationState()
        state.initialIndex = 200
        let rows = (0 ..< 500).map { KeyboardRow(id: id($0)) }
        state.update(rows)
        #expect(state.selection == id(200))
        #expect(state.scrollRevision == 1)
        state.update(Array(rows.prefix(10)))
        #expect(state.selection == id(9))
        #expect(state.scrollRevision == 2)
        state.update(Array(rows.prefix(10)))
        #expect(state.scrollRevision == 2)
    }

    @Test func selectionInvalidatesOnlyTheOldAndNewHighlights() {
        let state = KeyboardNavigationState()
        state.update((0 ..< 500).map { KeyboardRow(id: id($0)) })
        state.selection = id(10)
        let invalidated = Mutex<Set<Int>>([])
        for index in 0 ..< 500 {
            withObservationTracking {
                _ = state.highlight(for: id(index)).isSelected
            } onChange: {
                invalidated.withLock { _ = $0.insert(index) }
            }
        }
        state.selection = id(11)
        #expect(invalidated.withLock { $0 } == [10, 11])
        #expect(!state.highlight(for: id(10)).isSelected)
        #expect(state.highlight(for: id(11)).isSelected)
        #expect(state.highlight(for: id(11)) === state.highlight(for: id(11)))
    }

    @Test func unchangedRowsDoNotInvalidateSelectionAndRemovalReconcilesHighlight() {
        let state = KeyboardNavigationState()
        let rows = (0 ..< 3).map { KeyboardRow(id: id($0)) }
        state.update(rows)
        state.selection = id(2)
        let highlight = state.highlight(for: id(2))
        let invalidated = Mutex(false)
        withObservationTracking {
            _ = state.selection
        } onChange: {
            invalidated.withLock { $0 = true }
        }
        state.update(rows)
        #expect(!invalidated.withLock { $0 })
        state.update(Array(rows.prefix(2)))
        #expect(state.selection == id(1))
        #expect(!highlight.isSelected)
        #expect(state.highlight(for: id(1)).isSelected)
        state.update([])
        #expect(state.selection == nil)
    }

    @Test func indexedActionsKeepTheFirstMatchAndRefreshClosures() {
        var activated = 0
        let rows = [
            KeyboardRow(id: id(0)),
            KeyboardRow(id: id(0), activate: { activated = 1 }),
            KeyboardRow(id: id(1), activate: { activated = 2 }),
            KeyboardRow(id: id(1), activate: { activated = 3 }),
        ]
        let actions = KeyboardRow.actionsByValue(rows)
        #expect(actions[AnyHashable(0)] == nil)
        actions[AnyHashable(1)]?()
        #expect(activated == 2)
        KeyboardRow.actionsByValue([KeyboardRow(id: id(1), activate: { activated = 4 })])[AnyHashable(1)]?()
        #expect(activated == 4)
    }

    @Test func onlyImagesAreShownBesideThePanelAndTheyFollowTheirRow() {
        let tracker = ClipboardPreviewTracker()
        var shown: [ClipboardImagePreviewTarget?] = []
        tracker.connect(url: { _ in nil }, publish: { shown.append($0) })
        var image = ClipboardEntry(
            kind: .image, text: "image", byteCount: 1, appName: nil, date: Date(), fingerprint: "image"
        )
        image.pixelWidth = 400
        image.pixelHeight = 200
        let text = ClipboardEntry(
            kind: .text, text: "text", byteCount: 1, appName: nil, date: Date(), fingerprint: "text"
        )
        tracker.select(text)
        #expect(shown.isEmpty)
        // Chosen before its row has been laid out: nothing to align with yet.
        tracker.select(image)
        #expect(shown.isEmpty)
        tracker.setFrame(CGRect(x: 0, y: 40, width: 300, height: 44), for: image.id)
        #expect(shown.count == 1)
        #expect(shown.first??.rowFrame.minY == 40)
        #expect(shown.first??.pixelSize == CGSize(width: 400, height: 200))
        // Scrolling moves the row, and the picture follows.
        tracker.setFrame(CGRect(x: 0, y: 60, width: 300, height: 44), for: image.id)
        #expect(shown.count == 2)
        // Moving on to text, or closing the panel, hides it.
        tracker.select(text)
        #expect(shown.count == 3)
        #expect(shown.last == .some(nil))
        tracker.clear()
        #expect(shown.count == 3)
    }

    @Test func peekIsFittedToThePicturesShape() {
        #expect(ClipboardImagePeek.size(pixels: CGSize(width: 1624, height: 290)) == CGSize(width: 360, height: 64))
        #expect(ClipboardImagePeek.size(pixels: CGSize(width: 186, height: 760)) == CGSize(width: 88, height: 360))
        #expect(ClipboardImagePeek.size(pixels: CGSize(width: 40, height: 20)) == CGSize(width: 120, height: 60))
        #expect(ClipboardImagePeek.size(pixels: nil) == CGSize(width: 360, height: 360))
    }
}
