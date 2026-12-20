import GlassWorkCore
import SwiftUI

/// Where the picture of the chosen clipboard row should appear: the app puts a window beside the panel.
public struct ClipboardImagePreviewTarget: Equatable {
    public var id: UUID
    public var url: URL?
    public var pixelSize: CGSize?
    /// The row in the panel window's own coordinates, origin at the top left.
    public var rowFrame: CGRect

    public init(id: UUID, url: URL?, pixelSize: CGSize?, rowFrame: CGRect) {
        self.id = id
        self.url = url
        self.pixelSize = pixelSize
        self.rowFrame = rowFrame
    }
}

/// A larger picture of a clipboard image, shown in its own window beside the panel like a Quick Look peek.
public struct ClipboardImagePeek: View {
    public static let limit: CGFloat = 360
    private static let smallest: CGFloat = 120

    let url: URL?
    let size: CGSize
    @State private var image: CGImage?

    public init(url: URL?, size: CGSize) {
        self.url = url
        self.size = size
    }

    /// The picture's own shape, at most `limit` on the long side. A tiny picture is not blown up beyond a legible
    /// size, and a missing size gives a square.
    public static func size(pixels: CGSize?) -> CGSize {
        guard let pixels, pixels.width > 0, pixels.height > 0 else { return CGSize(width: limit, height: limit) }
        let long = max(pixels.width, pixels.height)
        let target = min(max(long, smallest), limit)
        let scale = target / long
        return CGSize(width: (pixels.width * scale).rounded(), height: (pixels.height * scale).rounded())
    }

    public var body: some View {
        Color.clear
            .frame(width: size.width, height: size.height)
            .overlay {
                if let image {
                    Image(decorative: image, scale: 1).resizable().scaledToFill()
                } else {
                    Color.secondary.opacity(0.15)
                }
            }
            .clipShape(.rect(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0.18), lineWidth: 1))
            .fixedSize()
            .task(id: url) { image = await ClipboardIcon.load(url, size: Int(Self.limit * 2)) }
    }
}

/// Follows the chosen row of the clipboard panel. Not observable: it only forwards to the app, so scrolling and
/// moving over rows never redraw the list.
@MainActor
final class ClipboardPreviewTracker {
    private var frames: [UUID: CGRect] = [:]
    private var selected: ClipboardEntry?
    private var url: (ClipboardEntry) -> URL? = { _ in nil }
    private var publish: (ClipboardImagePreviewTarget?) -> Void = { _ in }
    private var last: ClipboardImagePreviewTarget?

    func connect(
        url: @escaping (ClipboardEntry) -> URL?, publish: @escaping (ClipboardImagePreviewTarget?) -> Void
    ) {
        self.url = url
        self.publish = publish
    }

    func select(_ entry: ClipboardEntry?) {
        selected = entry?.kind == .image ? entry : nil
        update()
    }

    func setFrame(_ frame: CGRect, for id: UUID) {
        guard frames[id] != frame else { return }
        frames[id] = frame
        if selected?.id == id { update() }
    }

    func clear() {
        selected = nil
        update()
    }

    private func update() {
        var target: ClipboardImagePreviewTarget?
        if let entry = selected, let frame = frames[entry.id] {
            let pixels = entry.pixelWidth.flatMap { width in
                entry.pixelHeight.map { CGSize(width: width, height: $0) }
            }
            target = ClipboardImagePreviewTarget(id: entry.id, url: url(entry), pixelSize: pixels, rowFrame: frame)
        }
        guard target != last else { return }
        last = target
        publish(target)
    }
}
