import CoreGraphics
@testable import GlassWorkUI
import Testing

struct HubSizeTests {
    @Test func usesTheFullHeightWhenTheScreenAllowsIt() {
        #expect(HubView.size(maxHeight: nil) == CGSize(width: 700, height: 640))
        #expect(HubView.size(maxHeight: 900) == CGSize(width: 700, height: 640))
    }

    @Test func shrinksToASmallScreen() {
        #expect(HubView.size(maxHeight: 500) == CGSize(width: 700, height: 500))
    }
}
