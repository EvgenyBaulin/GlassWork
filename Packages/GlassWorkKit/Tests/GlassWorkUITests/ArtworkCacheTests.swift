import AppKit
import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

@MainActor
struct ArtworkCacheTests {
    /// A solid 1200 x 800 picture; different fill bytes give different data.
    private func png(_ fill: UInt8) throws -> Data {
        let bitmap = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 1200, pixelsHigh: 800, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        let pixels = try #require(bitmap.bitmapData)
        memset(pixels, Int32(fill), bitmap.bytesPerRow * bitmap.pixelsHigh)
        return try #require(bitmap.representation(using: .png, properties: [:]))
    }

    @Test func repeatedTrackReusesDecodedCoverAndChangedArtworkInvalidatesIt() throws {
        let cache = ArtworkCache()
        let red = try png(200)
        let blue = try png(90)
        let first = try #require(cache.prepared(red, id: "track"))
        #expect(cache.prepared(red, id: "track") === first)
        #expect(first.image.size.width <= 600)
        let changed = try #require(cache.prepared(blue, id: "track"))
        #expect(changed !== first)
        #expect(changed.tint != nil)
        #expect(cache.prepared(blue, id: "track") === changed)
        #expect(cache.prepared(Data([0]), id: "bad") == nil)
    }

    @Test func coversAreEvictedAtTheCacheLimit() throws {
        let cache = ArtworkCache(limit: 1)
        let data = try png(200)
        let first = try #require(cache.prepared(data, id: "one"))
        _ = cache.prepared(data, id: "two")
        #expect(cache.prepared(data, id: "one") !== first)
    }
}

@MainActor
struct ClipboardSizeCaptionTests {
    @Test func fileCaptionFormatsActualBytesAndOmitsUnknownSizes() {
        var file = ClipboardEntry(
            kind: .file, text: "/a.pdf", byteCount: 46000, appName: nil, date: Date(), fingerprint: "file"
        )
        #expect(clipboardPanelCaption(file, now: file.date).contains(Format.bytes(46000, style: .precise)))
        file.byteCount = 0
        #expect(!clipboardPanelCaption(file, now: file.date).contains("B"))
    }
}
