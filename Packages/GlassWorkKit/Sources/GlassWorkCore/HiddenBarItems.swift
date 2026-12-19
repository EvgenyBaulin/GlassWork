import CoreGraphics
import Foundation

/// Who put an item in the menu bar.
public enum MenuBarOwner: Sendable, Equatable {
    case macOS, app, glassWork
}

/// A menu bar item as the Hidden Bar and its Settings lists show it.
public struct HiddenBarItem: Sendable, Equatable, Identifiable {
    public var entry: MenuBarEntry
    public var section: MenuBarSection
    public var owner: MenuBarOwner
    /// macOS keeps the clock and Control Center at the right end; nothing can move them.
    public var isMovable: Bool

    public init(entry: MenuBarEntry, section: MenuBarSection, owner: MenuBarOwner, isMovable: Bool) {
        self.entry = entry
        self.section = section
        self.owner = owner
        self.isMovable = isMovable
    }

    public var id: String {
        entry.id
    }

    public var name: String {
        entry.name
    }

    /// Names the item across readings, shown or left out, so its picture is kept until the set of items
    /// changes. Not its width: a left-out item has none.
    public var pictureKey: String {
        let who = entry.bundleID ?? entry.appName
        let what = entry.identifier ?? entry.title ?? String(entry.index)
        return "\(who)|\(what)"
    }

    /// The same item after the bar was read again: its place among its app's items may have changed.
    /// An identifier names the item even when its title changes (a percentage, a time); without one the
    /// title does, and without either its place among the app's items.
    public func isSameItem(as other: HiddenBarItem) -> Bool {
        guard entry.pid == other.entry.pid else { return false }
        if let identifier = entry.identifier, identifier == other.entry.identifier {
            return true
        }
        guard entry.identifier == nil, other.entry.identifier == nil else { return false }
        if entry.title != nil || other.entry.title != nil {
            return entry.title == other.entry.title
        }
        return entry.index == other.entry.index
    }
}

/// Which items the Hidden Bar holds, in what order. Pure, so it is tested without any other app running.
public enum HiddenBarItems {
    /// Items macOS pins to the right end of the bar.
    static let fixedIdentifiers: Set<String> = ["com.apple.menuextra.clock", "com.apple.menuextra.controlcenter"]

    public static func owner(bundleID: String?, isOwn: Bool) -> MenuBarOwner {
        if isOwn {
            return .glassWork
        }
        return bundleID?.hasPrefix("com.apple.") == true ? .macOS : .app
    }

    /// The clock and Control Center stay at the right end, and macOS places Live Activities (such as a call or a
    /// privacy indicator) itself: a ⌘-drag moves none of them.
    public static func isMovable(_ entry: MenuBarEntry) -> Bool {
        guard let identifier = entry.identifier else { return true }
        return !fixedIdentifiers.contains(identifier) && !identifier.hasPrefix(liveActivityPrefix)
    }

    static let liveActivityPrefix = "live-activity"

    /// The "‹‹" mark macOS 27 draws for the items it left out ("menu-bar-overflow-indicator"). It is the menu
    /// bar's own, not an item to list.
    public static func isOverflowMark(_ entry: MenuBarEntry) -> Bool {
        guard entry.bundleID?.contains("MenuBarAgent") == true || entry.appName == "MenuBarAgent" else { return false }
        let identifier = entry.identifier?.lowercased() ?? ""
        let title = entry.title ?? ""
        return identifier.contains("hidden") || identifier.contains("overflow")
            || title.hasPrefix("Show Hidden") || title.hasPrefix("Hide Hidden")
    }

    /// How many items are out of sight: those left of a separator, and those the menu bar left out for lack of
    /// room. The menu bar's own mark is not an item.
    public static func hiddenCount(_ items: [HiddenBarItem]) -> Int {
        items.count(where: { $0.section != .visible || !$0.entry.isOnScreen })
    }

    /// What each hidden item of another app says about itself, by a key that stays while that text changes.
    public static func hiddenStatus(_ items: [HiddenBarItem]) -> [String: String] {
        var result: [String: String] = [:]
        for item in items where item.section != .visible && item.owner != .glassWork {
            guard let status = item.entry.status else { continue }
            let who = item.entry.bundleID ?? item.entry.appName
            result["\(who)|\(item.entry.identifier ?? String(item.entry.index))"] = status
        }
        return result
    }

    /// Every item in its section. Within a section, left to right as in the menu bar; items the menu bar left
    /// out have no place, so they follow in the order the apps listed them.
    public static func items(
        _ entries: [MenuBarEntry],
        separatorMaxX: Double?,
        alwaysHiddenMaxX: Double?,
        ownPID: Int32
    ) -> [HiddenBarItem] {
        let listed = entries.enumerated().filter { !isOverflowMark($0.element) }
        let items = listed.map { offset, entry in
            (offset, HiddenBarItem(
                entry: entry,
                section: MenuBarSearch.section(
                    of: entry,
                    separatorMaxX: separatorMaxX,
                    alwaysHiddenMaxX: alwaysHiddenMaxX
                ),
                owner: owner(bundleID: entry.bundleID, isOwn: entry.pid == ownPID),
                isMovable: isMovable(entry)
            ))
        }
        return items.sorted { lhs, rhs in
            let left = lhs.1, right = rhs.1
            if left.section != right.section {
                return order(left.section) < order(right.section)
            }
            switch (left.entry.isOnScreen, right.entry.isOnScreen) {
            case (true, true): return left.entry.minX < right.entry.minX
            case (true, false): return true
            case (false, true): return false
            case (false, false): return lhs.0 < rhs.0
            }
        }.map(\.1)
    }

    public static func section(_ items: [HiddenBarItem], _ section: MenuBarSection) -> [HiddenBarItem] {
        items.filter { $0.section == section }
    }

    /// Collapsed on macOS 27, the menu bar drops what does not fit, so hidden items have no place to read
    /// or picture. Then the bar has to open for a moment.
    public static func needsSurvey(_ items: [HiddenBarItem]) -> Bool {
        items.contains { $0.section != .visible && !$0.entry.isOnScreen }
    }

    /// The pictures to take: hidden items whose picture is not kept yet.
    public static func missingPictures(_ items: [HiddenBarItem], kept: Set<String>) -> [HiddenBarItem] {
        items.filter { $0.section != .visible && !kept.contains($0.pictureKey) }
    }

    /// Read while collapsed, the menu bar tells only which items are shown. When those and the whole set are
    /// what they were at the last full reading, the sections found then still hold, in that reading's order.
    public static func reuse(_ cached: [HiddenBarItem], for fresh: [HiddenBarItem]) -> [HiddenBarItem]? {
        guard !cached.isEmpty, cached.count == fresh.count else { return nil }
        let shownNow = Set(fresh.filter { $0.section == .visible && $0.entry.isOnScreen }.map(\.pictureKey))
        let shownThen = Set(cached.filter { $0.section == .visible }.map(\.pictureKey))
        guard shownNow == shownThen else { return nil }
        var unused = fresh
        var result: [HiddenBarItem] = []
        for old in cached {
            guard let index = unused.firstIndex(where: { $0.pictureKey == old.pictureKey }) else { return nil }
            var item = unused.remove(at: index)
            item.section = old.section
            result.append(item)
        }
        return result
    }

    /// Everything left of the GlassWork icon is hidden when no item that can move is shown. The icon and the
    /// separators are not among the items.
    public static func isEverythingHidden(_ items: [HiddenBarItem]) -> Bool {
        !items.contains { $0.section == .visible && $0.isMovable }
    }

    private static func order(_ section: MenuBarSection) -> Int {
        switch section {
        case .visible: 0
        case .hidden: 1
        case .alwaysHidden: 2
        }
    }
}

/// Where to ⌘-drag an item so it lands in another section. Frames are in top-left screen coordinates and are
/// read with both separators thin, so every item is on screen.
public enum HiddenBarMove {
    /// The menu bar puts a dropped item before the item under the pointer when the pointer is on that item's
    /// left part. Just right of the separator is the first shown place; just inside a separator's left edge
    /// is the last place left of it.
    public static func dropPoint(to target: MenuBarSection, separator: CGRect, alwaysHidden: CGRect?) -> CGPoint? {
        switch target {
        case .visible:
            return CGPoint(x: separator.maxX + 2, y: separator.midY)
        case .hidden:
            return CGPoint(x: separator.minX + 2, y: separator.midY)
        case .alwaysHidden:
            guard let alwaysHidden else { return nil }
            return CGPoint(x: alwaysHidden.minX + 2, y: alwaysHidden.midY)
        }
    }

    /// Where to take hold of an item: its middle.
    public static func grip(_ frame: CGRect) -> CGPoint {
        CGPoint(x: frame.midX, y: frame.midY)
    }

    /// The separator's mark sits at its right end, and is what a person would take hold of.
    public static func separatorGrip(_ separator: CGRect) -> CGPoint {
        CGPoint(x: separator.maxX - min(8, separator.width / 2), y: separator.midY)
    }

    /// Dropped on the GlassWork icon's left part, the separator lands right next to it.
    public static func besideHub(_ hub: CGRect) -> CGPoint {
        CGPoint(x: hub.minX + 2, y: hub.midY)
    }

    /// The pointer's way from one point to the other, as the menu bar expects a drag to arrive: in steps.
    public static func path(from start: CGPoint, to end: CGPoint, steps: Int) -> [CGPoint] {
        let count = max(1, steps)
        return (1 ... count).map { step in
            let share = Double(step) / Double(count)
            return CGPoint(x: start.x + (end.x - start.x) * share, y: start.y + (end.y - start.y) * share)
        }
    }

    /// Whether the item ended up where it was sent, after the bar was read again.
    public static func didLand(_ item: HiddenBarItem, in target: MenuBarSection, now items: [HiddenBarItem]) -> Bool {
        items.first { $0.isSameItem(as: item) }?.section == target
    }
}

/// Where a tile dragged inside the Hidden Bar goes when dropped.
public enum HiddenBarDragTarget {
    /// `dropY` is in the bar's own coordinates, top at 0. Above the bar is the menu bar; on the other row is
    /// that row's section. Anywhere else the tile goes back.
    public static func target(
        from section: MenuBarSection,
        dropY: Double,
        rows: [MenuBarSection: ClosedRange<Double>]
    ) -> MenuBarSection? {
        if dropY < 0 {
            return .visible
        }
        guard let row = rows.first(where: { $0.value.contains(dropY) })?.key, row != section else { return nil }
        return row
    }
}
