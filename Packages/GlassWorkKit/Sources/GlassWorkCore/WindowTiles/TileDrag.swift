import CoreGraphics

/// The card the island opens while a window is dragged to it: where its layouts stand, and where the pointer has
/// to be. All screen frames use the system's coordinates, with y growing upward.
public enum TileDropGrid {
    public static let columns = 4
    public static let cardWidth = 480.0
    public static let margin = 16.0
    public static let headerHeight = 30.0
    public static let headerSpacing = 12.0
    public static let spacing = 8.0
    public static let cellWidth = (cardWidth - margin * 2 - spacing * Double(columns - 1)) / Double(columns)
    public static let cellHeight = 62.0
    /// Space between the notch and the header.
    public static let topPadding = 12.0

    public static var rows: [[TileLayout]] {
        stride(from: 0, to: TileLayout.allCases.count, by: columns).map { start in
            Array(TileLayout.allCases[start ..< min(start + columns, TileLayout.allCases.count)])
        }
    }

    /// The header and the grid, without the notch and the margins around them.
    public static var contentHeight: Double {
        headerHeight + headerSpacing + Double(rows.count) * cellHeight + Double(rows.count - 1) * spacing
    }

    public static func cardSize(notchHeight: Double) -> CGSize {
        CGSize(width: cardWidth, height: notchHeight + topPadding + contentHeight + margin)
    }

    /// The layout's cell on the screen, for a card standing at `card`.
    public static func cell(_ layout: TileLayout, card: CGRect, notchHeight: Double) -> CGRect {
        let index = TileLayout.allCases.firstIndex(of: layout) ?? 0
        let left = card.minX + margin + Double(index % columns) * (cellWidth + spacing)
        let fromTop = notchHeight + topPadding + headerHeight + headerSpacing
            + Double(index / columns) * (cellHeight + spacing)
        return CGRect(x: left, y: card.maxY - fromTop - cellHeight, width: cellWidth, height: cellHeight)
    }

    public static func layout(at point: CGPoint, card: CGRect, notchHeight: Double) -> TileLayout? {
        TileLayout.allCases.first { cell($0, card: card, notchHeight: notchHeight).contains(point) }
    }

    /// The top middle of the screen where a dragged window opens the card.
    public static func openZone(notch: CGRect) -> CGRect {
        zone(notch: notch, side: 80, below: 8)
    }

    /// The wider band in which the front window is watched, to learn whether it is what is being dragged. It
    /// reaches lower than the menu bar, where a window still follows the pointer up and down.
    public static func watchZone(notch: CGRect) -> CGRect {
        zone(notch: notch, side: 160, below: 72)
    }

    /// The top edge is included: the pointer pushed against it sits exactly there.
    private static func zone(notch: CGRect, side: Double, below: Double) -> CGRect {
        CGRect(
            x: notch.minX - side, y: notch.minY - below,
            width: notch.width + side * 2, height: notch.height + below + 2
        )
    }
}

/// Where the pointer and the front window were at one moment of a drag.
public struct TileDragSample: Equatable, Sendable {
    public let pointer: CGPoint
    public let window: CGRect

    public init(pointer: CGPoint, window: CGRect) {
        self.pointer = pointer
        self.window = window
    }
}

/// Tells a window dragged by its title bar from any other drag: only that one carries the window with it.
public enum TileDragRule {
    public enum Verdict: Equatable, Sendable {
        /// Not enough has moved yet to tell.
        case undecided
        case window
        /// Files, a selection, a slider, a resize: nothing for the island's window card.
        case other
    }

    /// The window is read a moment after the pointer, so the two need not agree exactly.
    private static let lag = 24.0
    private static let moved = 3.0
    /// This far sideways with the window standing still, it is not the window being dragged.
    private static let giveUp = 48.0

    public static func verdict(
        first: TileDragSample, now: TileDragSample, isDragSession: Bool
    ) -> Verdict {
        // Files, text and tabs travel in a drag session of their own; a window does not.
        if isDragSession { return .other }
        if abs(now.window.width - first.window.width) > 1 || abs(now.window.height - first.window.height) > 1 {
            return .other
        }
        let pointerX = now.pointer.x - first.pointer.x
        let pointerY = now.pointer.y - first.pointer.y
        let windowX = now.window.minX - first.window.minX
        let windowY = now.window.minY - first.window.minY
        if abs(windowX) < moved, abs(windowY) < moved {
            return abs(pointerX) >= giveUp ? .other : .undecided
        }
        // Up and down the window may fall behind: the menu bar stops it while the pointer goes on.
        let followsAcross = abs(windowX - pointerX) <= lag
        let followsUpDown = windowY >= min(pointerY, 0) - lag && windowY <= max(pointerY, 0) + lag
        return followsAcross && followsUpDown ? .window : .undecided
    }
}
