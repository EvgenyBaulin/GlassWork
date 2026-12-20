import CoreGraphics
import Foundation

/// Where windows of the app may stand and how large they may be on a given screen. Pure, so it is tested for
/// every screen size without a screen. `visible` is always the screen's `visibleFrame`: the part not taken by the
/// menu bar and the system Dock.
public enum ScreenFit {
    /// How close a window may come to the edges of the visible frame.
    public static let margin = 8.0
    /// The space between a menu bar item's panel and the menu bar.
    public static let panelGap = 6.0
    /// The least a panel or card may shrink to before it gives up (a floor so the header stays readable).
    public static let panelFloor = 180.0

    /// The tallest a panel hanging under the menu bar may be.
    public static func maxPanelHeight(visible: CGRect) -> Double {
        max(visible.height - panelGap - margin, panelFloor)
    }

    /// The widest a card or panel may be.
    public static func maxWidth(visible: CGRect) -> Double {
        max(visible.width - 2 * margin, panelFloor)
    }

    /// A panel centred under its menu bar item: top edge just under the bar, fully inside `visible`.
    public static func panelFrame(size: CGSize, anchorMidX: Double, visible: CGRect) -> CGRect {
        let width = min(size.width, maxWidth(visible: visible))
        let height = min(size.height, maxPanelHeight(visible: visible))
        let low = visible.minX + margin
        let high = max(visible.maxX - width - margin, low)
        let x = min(max(anchorMidX - width / 2, low), high)
        return CGRect(x: x, y: visible.maxY - panelGap - height, width: width, height: height)
    }

    /// A window next to a rectangle (a desktop widget): on the right when it fits, else on the left, else shifted
    /// back onto the screen; kept inside `visible` vertically, top edge aligned with the anchor when possible.
    public static func besideFrame(size: CGSize, anchor: CGRect, gap: Double = 12, visible: CGRect) -> CGRect {
        let width = min(size.width, maxWidth(visible: visible))
        let height = min(size.height, max(visible.height - 2 * margin, panelFloor))
        let right = anchor.maxX + gap
        let left = anchor.minX - gap - width
        var x = right + width <= visible.maxX - margin ? right : left
        x = min(max(x, visible.minX + margin), max(visible.maxX - width - margin, visible.minX + margin))
        let top = min(anchor.maxY, visible.maxY - margin)
        let low = visible.minY + margin
        let y = min(max(top - height, low), max(visible.maxY - height - margin, low))
        return CGRect(x: x, y: y, width: width, height: height)
    }

    /// A small window beside a panel, centred on one of its rows: on the left when it fits there, else on the right,
    /// else shifted back onto the screen. `rowMidY` is in screen coordinates; the result stays inside `visible`.
    public static func peekFrame(
        size: CGSize, panel: CGRect, rowMidY: Double, gap: Double = 8, visible: CGRect
    ) -> CGRect {
        let left = panel.minX - gap - size.width
        let right = panel.maxX + gap
        var x = left >= visible.minX + margin ? left : right
        x = min(max(x, visible.minX + margin), max(visible.maxX - size.width - margin, visible.minX + margin))
        let low = visible.minY + margin
        let y = min(max(rowMidY - size.height / 2, low), max(visible.maxY - size.height - margin, low))
        return CGRect(x: x, y: y, width: size.width, height: size.height)
    }

    /// A window hanging below a point (the cursor): inside `visible`, flipped above the point when it would not fit
    /// below. The size is limited to the visible frame.
    public static func belowPointFrame(size: CGSize, point: CGPoint, visible: CGRect) -> CGRect {
        let width = min(size.width, maxWidth(visible: visible))
        let height = min(size.height, max(visible.height - 2 * margin, panelFloor))
        let x = min(max(point.x, visible.minX + margin), max(visible.maxX - width - margin, visible.minX + margin))
        let below = point.y - height
        let y = min(max(below, visible.minY + margin), max(visible.maxY - height - margin, visible.minY + margin))
        return CGRect(x: x, y: y, width: width, height: height)
    }

    /// A window centred across the visible frame at a share of its height (0 is the bottom edge, 1 the top), with the
    /// share naming where the window's top edge goes (`topShare`) or its bottom edge (`bottomShare`). Kept inside.
    public static func centredFrame(size: CGSize, topShare: Double? = nil, bottomShare: Double? = nil, visible: CGRect)
        -> CGRect
    {
        let width = min(size.width, maxWidth(visible: visible))
        let height = min(size.height, max(visible.height - 2 * margin, panelFloor))
        let wanted = if let topShare {
            visible.minY + visible.height * topShare - height
        } else {
            visible.minY + visible.height * (bottomShare ?? 0.5)
        }
        let low = visible.minY + margin
        let y = min(max(wanted, low), max(visible.maxY - height - margin, low))
        return CGRect(x: visible.midX - width / 2, y: y, width: width, height: height)
    }

    /// The tallest a Dock card may be above (or beside) the bar, so it never leaves the visible frame.
    ///
    /// - Parameter barEdge: Where the card starts: the bar's top for a bottom Dock; ignored for a side Dock.
    public static func maxCardHeight(visible: CGRect, barEdge: Double?, isVertical: Bool) -> Double {
        if isVertical || barEdge == nil {
            return max(visible.height - 2 * margin, panelFloor)
        }
        return max(visible.maxY - margin - (barEdge ?? visible.minY), panelFloor)
    }

    /// The widest a Dock card may be: the whole visible width above a bottom bar, the room beside a side bar.
    public static func maxCardWidth(visible: CGRect, barEdge: Double?, isVertical: Bool, atRight: Bool) -> Double {
        guard isVertical, let barEdge else { return maxWidth(visible: visible) }
        let room = atRight ? barEdge - visible.minX : visible.maxX - barEdge
        return max(room - 2 * margin, panelFloor)
    }

    /// Smallest and first size of the main window for a screen: never larger than the visible frame, and
    /// back to the design's 760×540 minimum and 900×640 start on a roomy one.
    public static func mainWindow(visible: CGRect) -> (minimum: CGSize, initial: CGSize) {
        let limit = CGSize(width: visible.width - 2 * margin, height: visible.height - 2 * margin)
        let minimum = CGSize(width: min(760, limit.width), height: min(540, limit.height))
        let initial = CGSize(
            width: max(min(900 * scale(visible), limit.width), minimum.width),
            height: max(min(640 * scale(visible), limit.height), minimum.height)
        )
        return (minimum, initial)
    }

    /// A large screen gets a proportionally larger first window (up to 1.5 times the design size).
    private static func scale(_ visible: CGRect) -> Double {
        min(max(visible.width / 1600, 1), 1.5)
    }

    /// The height of a scrolling list inside a card: its design height while the card fits in `room`, shorter
    /// (but never under three rows' worth) when the screen leaves less. `chrome` is everything else in the card.
    public static func scrollHeight(design: Double, chrome: Double, room: Double?) -> Double {
        guard let room else { return design }
        return max(min(design, room - chrome), min(design, 120))
    }
}
