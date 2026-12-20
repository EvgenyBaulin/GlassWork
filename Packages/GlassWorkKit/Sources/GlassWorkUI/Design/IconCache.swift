import AppKit
import GlassWorkCore

/// Keeps only display-sized bitmaps, with hard count and byte limits across app and file icons.
@MainActor
final class IconCache {
    static let shared = IconCache()

    private struct Entry {
        var image: NSImage?
        var pixels: Int
        var cost: Int
        var access: UInt64
    }

    private let countLimit: Int
    private let costLimit: Int
    private var entries: [String: Entry] = [:]
    private var clock: UInt64 = 0
    var count: Int { entries.count }
    var isEmpty: Bool { entries.isEmpty }
    private(set) var totalCost = 0

    init(countLimit: Int = 128, costLimit: Int = 32 * 1024 * 1024) {
        precondition(countLimit > 0 && costLimit > 0)
        self.countLimit = countLimit
        self.costLimit = costLimit
    }

    /// Icons are loaded again on demand, so memory pressure may drop them all.
    func removeAll() {
        entries.removeAll()
        totalCost = 0
    }

    func image(
        for key: String,
        size: CGFloat,
        scale: CGFloat = NSScreen.main?.backingScaleFactor ?? 2,
        resample: Bool = true,
        load: () -> NSImage?
    ) -> NSImage? {
        // Power-of-two sizes avoid new bitmaps as a Dock icon grows under the pointer.
        let requested = max(1, Int(ceil(size * scale)))
        var pixels = 1
        while pixels < requested {
            pixels *= 2
        }
        clock &+= 1
        if var entry = entries[key], entry.image == nil || entry.pixels >= pixels {
            entry.access = clock
            entries[key] = entry
            return entry.image
        }
        let source = load()
        // Unresampled icons keep every representation, so they are charged for the largest one.
        let image = resample ? source.flatMap { Self.bitmap($0, pixels: pixels) } : source
        let cost = image.map { resample ? pixels * pixels * 4 : Self.largestBitmapCost($0, fallback: pixels) } ?? 0
        if let old = entries.removeValue(forKey: key) {
            totalCost -= old.cost
        }
        // An unusually large requested icon can be drawn without making it a permanent cache resident.
        guard cost <= costLimit else { return image }
        while entries.count >= countLimit || totalCost + cost > costLimit {
            guard let oldest = entries.min(by: { $0.value.access < $1.value.access })?.key,
                  let removed = entries.removeValue(forKey: oldest) else { break }
            totalCost -= removed.cost
        }
        entries[key] = Entry(image: image, pixels: pixels, cost: cost, access: clock)
        totalCost += cost
        return image
    }

    private static func largestBitmapCost(_ image: NSImage, fallback pixels: Int) -> Int {
        let sizes = image.representations.map { $0.pixelsWide * $0.pixelsHigh }
        return max(sizes.max() ?? 0, pixels * pixels) * 4
    }

    private static func bitmap(_ source: NSImage, pixels: Int) -> NSImage? {
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ), let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        let size = CGSize(width: pixels, height: pixels)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.imageInterpolation = .high
        source.draw(in: CGRect(origin: .zero, size: size))
        NSGraphicsContext.restoreGraphicsState()
        let image = NSImage(size: size)
        image.addRepresentation(rep)
        return image
    }
}

/// Hooks the view-layer caches into the app-wide memory pressure reaction.
public enum UIMemoryCaches {
    /// Call once at launch. Each cache is rebuilt when a view next asks for it.
    public static func registerForMemoryPressure() {
        MemoryReliefCenter.register {
            Task { @MainActor in
                IconCache.shared.removeAll()
                ArtworkCache.shared.removeAll()
            }
        }
    }
}
