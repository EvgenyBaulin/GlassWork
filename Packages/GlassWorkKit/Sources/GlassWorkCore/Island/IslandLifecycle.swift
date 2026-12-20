import Foundation

public enum IslandPhase: Sendable, Equatable {
    case idle, peek, compact, expanded
}

public struct IslandLifecycle: Sendable, Equatable {
    public static let peekDelay: TimeInterval = 0.15
    public static let expandDelay: TimeInterval = 0.3
    public static let collapseDelay: TimeInterval = 1

    public private(set) var phase = IslandPhase.idle
    public var openMode: IslandOpenMode = .click
    public var hoverDelay: TimeInterval = Self.expandDelay
    public var automaticallyExpands = false
    public var expandedDuration: TimeInterval = 4
    public var hoverToExpand: Bool {
        get { openMode.allowsHover }
        set { openMode = newValue ? .hoverOrClick : .click }
    }

    /// A click on the peek opens the card even with no event, to show the mini widgets.
    public var opensWidgets = false
    private var hasEvents = false
    private var enteredAt: Date?
    private var exitedAt: Date?
    private var automaticUntil: Date?
    private var usesOriginalInteraction = false

    public var isAutomaticallyExpanded: Bool { phase == .expanded && automaticUntil != nil }

    public init(hoverToExpand: Bool = false) {
        self.hoverToExpand = hoverToExpand
        usesOriginalInteraction = true
    }

    public init(openMode: IslandOpenMode, hoverDelay: TimeInterval = Self.expandDelay) {
        self.openMode = openMode
        self.hoverDelay = IslandSettings.bounded(hoverDelay, within: 0 ... 1.5, fallback: Self.expandDelay)
    }

    public var nextDeadline: Date? {
        if phase == .expanded {
            return [automaticUntil, exitedAt?.addingTimeInterval(Self.collapseDelay)].compactMap(\.self).min()
        }
        guard let enteredAt else { return nil }
        if phase == .idle {
            return enteredAt.addingTimeInterval(canHoverOpen ? min(Self.peekDelay, hoverDelay) : Self.peekDelay)
        }
        return canHoverOpen ? enteredAt.addingTimeInterval(hoverDelay) : nil
    }

    public mutating func pointerEntered(at date: Date) {
        if enteredAt == nil {
            enteredAt = date
        }
        exitedAt = nil
        if openMode.allowsHover { automaticUntil = nil }
    }

    public mutating func pointerExited(at date: Date) {
        enteredAt = nil
        if phase == .expanded, openMode.allowsHover || usesOriginalInteraction {
            if exitedAt == nil {
                exitedAt = date
            }
        } else if phase == .peek {
            phase = .idle
        }
    }

    public mutating func clicked() {
        if !usesOriginalInteraction {
            guard openMode.allowsClick || phase == .expanded else { return }
            if phase == .expanded {
                collapse()
            } else if hasEvents || opensWidgets {
                phase = .expanded
                enteredAt = nil
                exitedAt = nil
                automaticUntil = nil
            }
            return
        }
        switch phase {
        case .idle: phase = .peek
        case .peek: phase = opensWidgets ? .expanded : .peek
        case .compact: phase = .expanded
        case .expanded: collapse()
        }
    }

    /// Explicit keyboard opening keeps the card up until focus leaves or the user dismisses it.
    public mutating func openFromKeyboard() {
        phase = .expanded
        enteredAt = nil
        exitedAt = nil
        automaticUntil = nil
    }

    public mutating func escape() {
        if phase == .expanded {
            collapse()
        }
    }

    public mutating func clickedOutside() {
        if phase == .expanded {
            collapse()
        }
    }

    public mutating func eventsChanged(hasEvents: Bool) {
        self.hasEvents = hasEvents
        if phase != .expanded {
            if hasEvents {
                phase = .compact
            } else if phase == .compact {
                phase = .idle
            }
        }
    }

    /// Only a new event calls this; refreshed payloads never prolong the expanded state.
    public mutating func eventArrived(at date: Date) {
        guard automaticallyExpands, phase != .expanded else { return }
        phase = .expanded
        automaticUntil = date.addingTimeInterval(IslandSettings.bounded(
            expandedDuration, within: 1 ... 30, fallback: 4
        ))
        exitedAt = nil
    }

    public mutating func setAutomaticExpansion(_ enabled: Bool) {
        automaticallyExpands = enabled
        if !enabled, automaticUntil != nil { collapse() }
    }

    public mutating func apply(_ settings: IslandSettings) {
        if openMode != settings.openMode {
            enteredAt = nil
            exitedAt = nil
        }
        usesOriginalInteraction = false
        openMode = settings.openMode
        hoverDelay = IslandSettings.bounded(settings.hoverDelay, within: 0 ... 1.5, fallback: Self.expandDelay)
        expandedDuration = settings.expandedDuration
        opensWidgets = true
        setAutomaticExpansion(settings.automaticallyExpands)
    }

    public mutating func reset() {
        phase = .idle
        hasEvents = false
        enteredAt = nil
        exitedAt = nil
        automaticUntil = nil
    }

    public mutating func tick(at date: Date) {
        if phase == .expanded {
            if let deadline = nextDeadline, date >= deadline {
                collapse()
            }
            return
        }
        guard let enteredAt else { return }
        if phase == .idle, date >= enteredAt.addingTimeInterval(Self.peekDelay) {
            phase = .peek
        }
        if canHoverOpen, date >= enteredAt.addingTimeInterval(hoverDelay) {
            phase = .expanded
        }
    }

    private var canHoverOpen: Bool {
        openMode.allowsHover && (hasEvents || (!usesOriginalInteraction && opensWidgets))
    }

    private mutating func collapse() {
        phase = hasEvents ? .compact : .idle
        enteredAt = nil
        exitedAt = nil
        automaticUntil = nil
    }
}
