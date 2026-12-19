import AppKit

/// The separator's mark.
enum SeparatorMarkImage {
    /// The double chevron with the count of hidden items before it, drawn in one colour so the menu bar tints
    /// both as it tints its own marks.
    static func make(symbol: String?, count: String?) -> NSImage? {
        // The size and weight of the menu bar's own chevrons: medium, 13 pt, a template image.
        let chevron = symbol
            .flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }?
            .withSymbolConfiguration(.init(pointSize: 13, weight: .medium))
        guard let count else { return chevron }
        let text = NSAttributedString(string: count, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold),
            .foregroundColor: NSColor.black,
        ])
        let textSize = text.size()
        let textWidth = ceil(textSize.width)
        let chevronSize = chevron?.size ?? .zero
        let gap: CGFloat = chevron == nil ? 0 : 2
        let height = max(ceil(textSize.height), chevronSize.height)
        let size = NSSize(width: textWidth + gap + chevronSize.width, height: height)
        return NSImage(size: size, flipped: false) { _ in
            text.draw(at: NSPoint(x: 0, y: (height - textSize.height) / 2))
            chevron?.draw(in: NSRect(
                x: textWidth + gap,
                y: (height - chevronSize.height) / 2,
                width: chevronSize.width,
                height: chevronSize.height
            ))
            return true
        }
    }
}
