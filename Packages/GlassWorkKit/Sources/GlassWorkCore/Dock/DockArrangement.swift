import Foundation

/// One place in the bar. Every slot is one even step, so the bar's layout and hover stay as they are.
public enum DockSlot: Sendable, Equatable, Identifiable {
    case item(DockItem)
    case previousPage
    case nextPage
    case trash
    /// A recently used app that is not pinned.
    case recent(DockApp)
    /// An app that is running and not pinned.
    case running(DockApp)
    /// A window minimised from any app.
    case minimized(DockMinimizedWindow)

    public var id: String {
        switch self {
        case let .item(item): item.id
        case .previousPage: "previous-page"
        case .nextPage: "next-page"
        case .trash: "trash"
        case let .recent(app): "recent-\(app.path)"
        case let .running(app): "running-\(app.path)"
        case let .minimized(window): "minimized-\(window.id)"
        }
    }
}

/// What the bar shows in the room it has. Pure, so paging is testable without a screen.
///
/// Apps and folders come first, then widgets, then stacks, as in the design. Widgets that do not fit are shown a
/// set at a time. Apps and stacks never page: when even they do not fit, icons shrink.
public struct DockArrangement: Sendable, Equatable {
    /// Below this an icon can no longer be told apart.
    public static let smallestIcon = 20.0
    /// The previous and next buttons.
    private static let pagerSlots = 2

    public let slots: [DockSlot]
    /// Slots followed by a divider. Dividers sit in the gap between slots and take no room of their own.
    public let dividers: Set<Int>
    public let iconSize: Double
    public let page: Int
    public let pageCount: Int
    /// Widgets not in the set on show.
    public let hiddenWidgets: Int

    /// - Parameter length: The room along the screen's edge.
    /// - Parameter page: The set of widgets wanted. A page that no longer exists falls back to the last one.
    /// - Parameter showsTrash: The Trash goes last, after the stacks.
    /// - Parameter recents: Apps used lately and not pinned, after a divider that follows the apps and widgets.
    /// - Parameter minimized: Minimised windows, in their own section before the Trash.
    /// - Parameter running: Apps that are running and not pinned, between the pinned apps and the widgets.
    public init(
        items: [DockItem],
        iconSize: Double,
        length: Double,
        page: Int = 0,
        showsTrash: Bool = false,
        recents: [DockApp] = [],
        running: [DockApp] = [],
        minimized: [DockMinimizedWindow] = []
    ) {
        let apps = items.filter(\.isAppLike)
        let widgets = items.filter(\.isWidget)
        let stacks = items.filter(\.isStack)
        let extra = (showsTrash ? 1 : 0) + recents.count + running.count + minimized.count
        let fit = Self.fit(
            widgets: widgets,
            fixed: apps.count + stacks.count + extra,
            iconSize: iconSize,
            length: length,
            page: page
        )
        let (size, set, current, count) = (fit.size, fit.set, fit.current, fit.count)

        var slots = apps.map(DockSlot.item)
        var dividers = Set<Int>()
        func close() {
            if !slots.isEmpty {
                dividers.insert(slots.count - 1)
            }
        }
        if !running.isEmpty {
            close()
            slots += running.map(DockSlot.running)
        }
        if !set.isEmpty {
            close()
            if current > 0 {
                slots.append(.previousPage)
            }
            slots += set.map(DockSlot.item)
            if count > 1 {
                slots.append(.nextPage)
            }
        }
        // The Trash sits with the stacks, without a divider of its own, as in the system Dock. Minimised windows
        // make a section of their own right before it.
        let bin: [DockSlot] = showsTrash ? [.trash] : []
        var groups = [recents.map(DockSlot.recent), stacks.map(DockSlot.item)]
        if minimized.isEmpty {
            groups[1] += bin
        } else {
            groups.append(minimized.map(DockSlot.minimized) + bin)
        }
        for group in groups where !group.isEmpty {
            close()
            slots += group
        }
        self.slots = slots
        self.dividers = dividers
        self.iconSize = size
        self.page = current
        pageCount = count
        hiddenWidgets = widgets.count - set.count
    }

    /// How big icons are, and which set of widgets shows, in the room there is.
    private struct Fit {
        var size: Double
        var set: [DockItem]
        var current = 0
        var count = 1
    }

    /// - Parameter fixed: Everything but the widgets.
    private static func fit(widgets: [DockItem], fixed: Int, iconSize: Double, length: Double, page: Int) -> Fit {
        guard DockBarLayout.restWidth(count: fixed + widgets.count, base: iconSize) > length else {
            return Fit(size: iconSize, set: widgets)
        }
        let needsPager = !widgets.isEmpty
        let least = fixed + (needsPager ? 1 + pagerSlots : 0)
        let size = min(iconSize, Self.iconSize(toFit: least, in: length))
        guard needsPager else { return Fit(size: size, set: widgets) }
        let room = max(capacity(base: size, length: length) - fixed - pagerSlots, 1)
        let count = (widgets.count + room - 1) / room
        let current = min(max(page, 0), count - 1)
        let set = Array(widgets[(current * room) ..< min((current + 1) * room, widgets.count)])
        return Fit(size: size, set: set, current: current, count: count)
    }

    private static func capacity(base: Double, length: Double) -> Int {
        let room = length - 2 * DockBarLayout.padding + DockBarLayout.spacing
        return Int((room / (base + DockBarLayout.spacing)).rounded(.down))
    }

    private static func iconSize(toFit count: Int, in length: Double) -> Double {
        guard count > 0 else { return .infinity }
        let room = length - 2 * DockBarLayout.padding + DockBarLayout.spacing
        return max((room / Double(count) - DockBarLayout.spacing).rounded(.down), smallestIcon)
    }
}

private extension DockItem {
    var isAppLike: Bool {
        switch self {
        case .app, .folder: true
        case .widget, .stack: false
        }
    }

    var isWidget: Bool {
        if case .widget = self {
            return true
        }
        return false
    }

    var isStack: Bool {
        if case .stack = self {
            return true
        }
        return false
    }
}
