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

/// The names macOS saves the items under. A name it has seen keeps the place macOS remembers for it, whatever
/// is saved, so putting a wrong order right takes the next generation of names.
public struct HiddenBarItemNames: Sendable, Equatable {
    /// The first generation macOS 27 has no remembered places for.
    public static let firstGeneration = 3

    public let generation: Int

    /// `generation` as saved; 0 or anything older than the first one means the first one.
    public init(generation: Int) {
        self.generation = max(generation, Self.firstGeneration)
    }

    public var hub: String {
        "GlassWorkHub\(generation)"
    }

    public var toggle: String {
        "GlassWorkToggle\(generation)"
    }

    public var separator: String {
        "GlassWorkSeparator\(generation)"
    }

    public var alwaysHidden: String {
        "GlassWorkAlwaysHiddenSeparator\(generation)"
    }
}

/// The order the items have to be in, left to right: always-hidden separator, separator, toggle, GlassWork icon.
public enum HiddenBarOrder {
    /// Where the GlassWork icon starts. Measured on macOS 27: places up to about 170 are all drawn at the same
    /// spot beside Control Center in no order we can rely on, and 0 is drawn far left. From 180 on, items follow
    /// their place in order, and macOS's own items (Wi-Fi, Battery, ...) sit left of it, so they hide.
    public static let hubStart: CGFloat = 180
    /// The lowest place whose order is kept.
    public static let lowest: CGFloat = 175
    /// Where an always-hidden separator starts: left of the module items, which start at 400.
    public static let alwaysHiddenStart: CGFloat = 470

    /// Whether the saved places are in order. A missing place is not: the item would be put wherever macOS likes.
    public static func isValid(_ positions: HiddenBarPositions, hasAlwaysHidden: Bool) -> Bool {
        guard let hub = positions.hub, let toggle = positions.toggle, let separator = positions.separator,
              hub >= lowest, hub < toggle, toggle < separator
        else { return false }
        guard hasAlwaysHidden else { return true }
        guard let alwaysHidden = positions.alwaysHidden else { return false }
        return separator < alwaysHidden
    }

    /// Places that are in order. Valid places are returned as they are, so a ⌘-dragged icon keeps its place; a
    /// wrong order is put right by moving the toggle and separators beside the icon.
    public static func repaired(_ positions: HiddenBarPositions, hasAlwaysHidden: Bool) -> HiddenBarPositions {
        if isValid(positions, hasAlwaysHidden: hasAlwaysHidden) { return positions }
        let hub = positions.hub.flatMap { $0 >= lowest ? $0 : nil } ?? hubStart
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
