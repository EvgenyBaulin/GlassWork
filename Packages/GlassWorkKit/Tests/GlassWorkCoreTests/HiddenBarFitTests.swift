import Foundation
@testable import GlassWorkCore
import Testing

struct HiddenBarFitTests {
    @Test func aNotchedDisplayKeepsRoomForTheMenuBarsOwnMark() {
        // The 2056 pt built-in display: the notch's right part of the bar begins at 1138.
        let limit = HiddenBarFit.leftLimit(screenMinX: 0, screenWidth: 2056, notchRightMinX: 1138)
        #expect(limit == 1138 + HiddenBarFit.overflowReserve)
    }

    @Test func aDisplayWithoutANotchLeavesAShareToTheAppMenus() {
        #expect(HiddenBarFit.leftLimit(screenMinX: 0, screenWidth: 1920, notchRightMinX: nil) == 384)
        // A second display to the right starts further along.
        #expect(HiddenBarFit.leftLimit(screenMinX: 2056, screenWidth: 1920, notchRightMinX: nil) == CGFloat(2440))
    }

    @Test func theSeparatorFillsTheRoomLeftOfIt() {
        let limit = HiddenBarFit.leftLimit(screenMinX: 0, screenWidth: 2056, notchRightMinX: 1138)
        let length = HiddenBarFit.length(rightEdge: 1786, leftLimit: limit, chrome: 4, thin: 16, screenWidth: 2056)
        #expect(length == CGFloat(524))
    }

    @Test(arguments: [1280.0, 1440, 1512, 1728, 1920, 2056, 3008])
    func theSeparatorNeverReachesTheWidthOfTheDisplay(width: Double) {
        let length = HiddenBarFit.length(rightEdge: width - 10, leftLimit: 0, chrome: 4, thin: 16, screenWidth: width)
        #expect(length < width)
        #expect(length >= 16)
    }

    @Test func noRoomKeepsItThin() {
        #expect(HiddenBarFit.length(rightEdge: 1150, leftLimit: 1258, chrome: 4, thin: 16, screenWidth: 2056) == 16)
    }

    @Test func shorteningTakesSmallStepsAndStops() {
        #expect(HiddenBarFit.shorter(than: 500, thin: 16, taken: 0) == 500 - HiddenBarFit.step)
        #expect(HiddenBarFit.shorter(than: 500, thin: 16, taken: HiddenBarFit.maxSteps) == nil)
        #expect(HiddenBarFit.shorter(than: 30, thin: 16, taken: 0) == nil)
    }

    /// The menu bar shows the separator up to `limit` and leaves it out above: the steps end under the limit.
    @Test(arguments: [100.0, 399, 400, 629])
    func shorteningEndsUnderTheLimit(limit: Double) {
        var length: CGFloat = 630
        var taken = 0
        while length > limit, let next = HiddenBarFit.shorter(than: length, thin: 16, taken: taken) {
            length = next
            taken += 1
        }
        #expect(length <= limit || taken == HiddenBarFit.maxSteps)
    }
}
