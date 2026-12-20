import AppKit
import ImageIO

/// Small decoded covers and their accent, shared by the island, widgets and menu bar.
@MainActor
final class ArtworkCache {
    static let shared = ArtworkCache()

    final class Prepared {
        let image: NSImage
        let tint: NSColor?
        let data: Data

        init(image: NSImage, tint: NSColor?, data: Data) {
            self.image = image
            self.tint = tint
            self.data = data
        }
    }

    private var entries: [String: Prepared] = [:]
    private var order: [String] = []
    private let limit: Int

    init(limit: Int = 16) { self.limit = max(limit, 1) }

    func removeAll() {
        entries.removeAll()
        order.removeAll()
    }

    func prepared(_ data: Data, id: String? = nil) -> Prepared? {
        let key = id ?? "data:\(data.hashValue)"
        if let existing = entries[key], existing.data == data { return existing }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let decoded = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceThumbnailMaxPixelSize: 600,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceShouldCacheImmediately: true,
              ] as CFDictionary) else { return nil }
        let bitmap = NSBitmapImageRep(cgImage: decoded)
        let result = Prepared(
            image: NSImage(cgImage: decoded, size: .zero),
            tint: bitmap.colorAt(x: decoded.width / 2, y: decoded.height / 2), data: data
        )
        entries[key] = result
        order.removeAll { $0 == key }
        order.append(key)
        while order.count > limit { entries[order.removeFirst()] = nil }
        return result
    }
}
