import Foundation
import ImageIO
import os

/// Bounded, shared across the history, quick paste and island. Decoding runs on this actor's executor.
public actor ClipboardThumbnails {
    public static let shared = ClipboardThumbnails()
    private let cache = NSCache<NSString, CGImage>()
    private let log = Logger(subsystem: "io.github.evgenybaulin.GlassWork", category: "clipboard")

    public init() {
        cache.totalCostLimit = 24 * 1024 * 1024
        cache.countLimit = 256
    }

    /// Decoded thumbnails can be made again from the files, so memory pressure may drop them all.
    public func removeAll() {
        cache.removeAllObjects()
    }

    public func load(_ url: URL, size: Int) -> CGImage? {
        let key = "\(url.absoluteString):\(size)" as NSString
        if let image = cache.object(forKey: key) { return image }
        // A missing disk thumbnail can be rebuilt from the original without decoding it at full size.
        let original = url.deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Images").appending(path: url.lastPathComponent)
        var decoded = Self.source(url).flatMap { Self.downsample($0, size: size) }
        if decoded == nil {
            log.warning("Skipped 1 unreadable clipboard thumbnail")
            if url.deletingLastPathComponent().lastPathComponent == "Thumbnails" {
                decoded = Self.source(original).flatMap { Self.downsample($0, size: size) }
            }
        }
        guard let image = decoded else { return nil }
        cache.setObject(image, forKey: key, cost: image.bytesPerRow * image.height)
        return image
    }

    public func load(data: Data, size: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(
            data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary
        ) else { return nil }
        return Self.downsample(source, size: size)
    }

    /// Called by disk persistence on its executor when an image is captured or migrated.
    static func png(from url: URL, size: Int) -> Data? {
        guard let source = source(url), let image = downsample(source, size: size) else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    private static func source(_ url: URL) -> CGImageSource? {
        CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary)
    }

    private static func downsample(_ source: CGImageSource, size: Int) -> CGImage? {
        guard size > 0 else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: size,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
