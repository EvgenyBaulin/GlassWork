import Foundation
@testable import GlassWorkCore
import Testing

struct HiddenBarFitTests {
    @Test func theSeparatorFillsTheRoomLeftOfIt() {
        // Measured on a notched display: the separator ends at 1786, the notch ends at 1138.
        #expect(HiddenBarFit.length(separatorMaxX: 1786, leftLimit: 1138, chrome: 18, thin: 16) == 630)
    }

    @Test func noRoomKeepsItThin() {
        #expect(HiddenBarFit.length(separatorMaxX: 1150, leftLimit: 1138, chrome: 18, thin: 16) == 16)
    }

    @Test func aGuessThatIsShownIsTaken() {
        var search = HiddenBarFitSearch(thin: 16, guess: 630)
        #expect(search.candidate == 630)
        search.report(isShown: true)
        #expect(search.isDone)
        #expect(search.candidate == 630)
    }

    /// The menu bar shows the separator up to `limit` and leaves it out above.
    @Test(arguments: [17.0, 100, 399, 400, 401, 629, 1500])
    func theSearchEndsJustUnderTheLimit(limit: Double) {
        var search = HiddenBarFitSearch(thin: 16, guess: 1800)
        var steps = 0
        while !search.isDone, steps < 20 {
            search.report(isShown: search.candidate <= limit)
            steps += 1
        }
        #expect(search.isDone)
        #expect(steps <= 9)
        #expect(search.candidate <= limit)
        #expect(limit - search.candidate <= HiddenBarFitSearch.resolution)
    }

    @Test func aGuessNoWiderThanThinIsDoneAtOnce() {
        let search = HiddenBarFitSearch(thin: 16, guess: 10)
        #expect(search.isDone)
        #expect(search.candidate == 16)
    }
}
