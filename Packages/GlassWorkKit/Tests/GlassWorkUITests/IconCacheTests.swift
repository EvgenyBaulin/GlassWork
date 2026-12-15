import AppKit
@testable import GlassWorkUI
import Testing

@MainActor
struct IconCacheTests {
    private func source() -> NSImage {
        NSImage(size: CGSize(width: 1024, height: 1024), flipped: false) { rect in
            NSColor.red.setFill()
            rect.fill()
            return true
        }
    }

    @Test func retainsOnlyTheRequestedPixels() throws {
        let cache = IconCache()
        let original = source()
        let image = try #require(cache.image(for: "icon", size: 28, scale: 2) { original })
        let rep = try #require(image.representations.first as? NSBitmapImageRep)
        #expect(image !== original)
        #expect(image.representations.count == 1)
        #expect(rep.pixelsWide == 64)
        #expect(rep.pixelsHigh == 64)
        #expect(cache.totalCost == 64 * 64 * 4)
    }

    @Test func hitsRefreshRecencyAndCountEvictsTheOldest() throws {
        let cache = IconCache(countLimit: 2)
        let first = try #require(cache.image(for: "first", size: 16, scale: 1, load: source))
        _ = cache.image(for: "second", size: 16, scale: 1, load: source)
        let hit = cache.image(for: "first", size: 16, scale: 1) {
            Issue.record("A cache hit must not reload the icon")
            return nil
        }
        #expect(hit === first)
        _ = cache.image(for: "third", size: 16, scale: 1, load: source)
        var reloaded = false
        _ = cache.image(for: "second", size: 16, scale: 1) {
            reloaded = true
            return source()
        }
        #expect(reloaded)
        #expect(cache.count == 2)
    }

    @Test func byteLimitEvictsBeforeTheCountLimit() {
        let cache = IconCache(countLimit: 20, costLimit: 2 * 16 * 16 * 4)
        for index in 0 ..< 20 {
            _ = cache.image(for: "\(index)", size: 16, scale: 1, load: source)
            #expect(cache.count <= 2)
            #expect(cache.totalCost <= 2 * 16 * 16 * 4)
        }
    }

    @Test func growingAnIconReplacesItsSmallerBitmap() throws {
        let cache = IconCache()
        let small = try #require(cache.image(for: "icon", size: 16, scale: 1, load: source))
        let large = try #require(cache.image(for: "icon", size: 30, scale: 2, load: source))
        #expect(small !== large)
        #expect(cache.count == 1)
        #expect(cache.totalCost == 64 * 64 * 4)
        #expect(cache.image(for: "icon", size: 31, scale: 2) { nil } === large)
    }

    @Test func oversizedIconsAreReturnedWithoutDisplacingSmallOnes() throws {
        let cache = IconCache(costLimit: 16 * 16 * 4)
        let small = try #require(cache.image(for: "small", size: 16, scale: 1, load: source))
        #expect(cache.image(for: "large", size: 64, scale: 1, load: source) != nil)
        #expect(cache.count == 1)
        #expect(cache.totalCost == 16 * 16 * 4)
        #expect(cache.image(for: "small", size: 16, scale: 1) { nil } === small)
    }

    @Test func missingIconsCanBeRetried() {
        let cache = IconCache()
        #expect(cache.image(for: "icon", size: 16) { nil } == nil)
        #expect(cache.isEmpty)
        #expect(cache.image(for: "icon", size: 16, load: source) != nil)
        #expect(cache.count == 1)
    }
}
