import Foundation

/// The saved places of the GlassWork icon, the toggle and the separators. macOS counts a place from the right
/// edge of the menu bar, so a smaller number is closer to the clock.
public struct HiddenBarPositions: Sendable, Equatable {
    public var hub: CGFloat?
    public var toggle: CGFloat?
    public var separator: CGFloat?
    public var alwaysHidden: CGFloat?

    public init(hub: CGFloat? = nil, toggle: CGFloat? = nil, separator: CGFloat? = nil, alwaysHidden: CGFloat? = nil) {
        self.hub = hub
        self.toggle = toggle
        self.separator = separator
        self.alwaysHidden = alwaysHidden
    }
}

/// The order the items have to be in, left to right: always-hidden separator, separator, toggle, GlassWork icon.
public enum HiddenBarOrder {
    /// Where an always-hidden separator starts: far left, so nothing begins out of reach left of it.
    public static let alwaysHiddenStart: CGFloat = 800

    /// Whether the saved places are in order. A missing place is not: the item would be put wherever macOS likes.
    public static func isValid(_ positions: HiddenBarPositions, hasAlwaysHidden: Bool) -> Bool {
        guard let hub = positions.hub, let toggle = positions.toggle, let separator = positions.separator,
              hub < toggle, toggle < separator
        else { return false }
        guard hasAlwaysHidden else { return true }
        guard let alwaysHidden = positions.alwaysHidden else { return false }
        return separator < alwaysHidden
    }

    /// Places that are in order. Valid places are returned as they are, so a ⌘-dragged icon keeps its place; a
    /// wrong order is put right by moving the toggle and separators beside the icon.
    public static func repaired(_ positions: HiddenBarPositions, hasAlwaysHidden: Bool) -> HiddenBarPositions {
        if isValid(positions, hasAlwaysHidden: hasAlwaysHidden) { return positions }
        let hub = positions.hub ?? 0
        let toggle = hub + 1
        let separator = toggle + 1
        var result = HiddenBarPositions(hub: hub, toggle: toggle, separator: separator)
        if hasAlwaysHidden {
            let kept = positions.alwaysHidden.flatMap { $0 > separator ? $0 : nil }
            result.alwaysHidden = kept ?? max(alwaysHiddenStart, separator + 1)
        }
        return result
    }

    /// Whether the windows on screen are in order, for when the user ⌘-drags one across another. `nil` edges
    /// are items that are not shown. A pixel of slack for rounding.
    public static func isInOrder(
        hubMinX: CGFloat?,
        toggle: ClosedRange<CGFloat>,
        separator: ClosedRange<CGFloat>,
        alwaysHiddenMaxX: CGFloat?
    ) -> Bool {
        let slack: CGFloat = 1
        guard toggle.lowerBound >= separator.upperBound - slack else { return false }
        if let hubMinX, hubMinX < toggle.upperBound - slack { return false }
        if let alwaysHiddenMaxX, alwaysHiddenMaxX > separator.lowerBound + slack { return false }
        return true
    }
}
