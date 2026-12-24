import CoreGraphics
import Foundation

/// The owner's timing preferences, independent of the settings used to suppress the system Dock.
public struct DockRevealTiming: Sendable, Equatable {
    public let revealDelay: TimeInterval
    public let animationDuration: TimeInterval
    public let hideDelay: TimeInterval

    public init(originalDelay: Double? = nil, timeModifier: Double? = nil) {
        revealDelay = Self.valid(originalDelay, fallback: 0.5)
        // Despite its name, the system preference specifies the animation time in seconds.
        animationDuration = Self.valid(timeModifier, fallback: 0.5)
        hideDelay = 0.1
    }

    private static func valid(_ value: Double?, fallback: Double) -> Double {
        guard let value, value.isFinite, value >= 0 else { return fallback }
        return value
    }

    public enum Animation: Sendable {
        case slide, fade, immediate
    }

    public func animation(reduceMotion: Bool) -> Animation {
        animationDuration == 0 ? .immediate : (reduceMotion ? .fade : .slide)
    }
}

/// One display in AppKit's bottom-left coordinates. IDs survive screen list reordering.
public struct DockRevealDisplay: Sendable, Equatable {
    public var id: UInt32
    public var frame: CGRect
    public var isFullScreen: Bool

    public init(id: UInt32, frame: CGRect, isFullScreen: Bool = false) {
        self.id = id
        self.frame = frame
        self.isFullScreen = isFullScreen
    }
}

public enum DockRevealEdge {
    /// A shared boundary is a passage to another display, not an edge that can stop the pointer.
    /// Only the exposed portions of partially overlapping edges can summon the Dock.
    public static func display(
        at pointer: CGPoint, position: DockPosition, displays: [DockRevealDisplay], separateSpaces: Bool
    ) -> UInt32? {
        let eligible = separateSpaces ? displays : Array(displays.prefix(1))
        return eligible.first { display in
            guard DockAutoHide.touchesEdge(pointer, position: position, screen: display.frame) else { return false }
            var beyond = pointer
            switch position {
            case .bottom: beyond.y = display.frame.minY - 1
            case .left: beyond.x = display.frame.minX - 1
            case .right: beyond.x = display.frame.maxX + 1
            }
            return !displays.contains { $0.id != display.id && $0.frame.contains(beyond) }
        }?.id
    }
}

/// Independent reasons an already revealed Dock must stay on its current display.
public struct DockRevealHolds: OptionSet, Sendable {
    public let rawValue: Int

    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let menu = Self(rawValue: 1 << 0)
    public static let popup = Self(rawValue: 1 << 1)
    public static let widget = Self(rawValue: 1 << 2)
    public static let drag = Self(rawValue: 1 << 3)
    public static let launch = Self(rawValue: 1 << 4)
}

/// Event-driven reveal policy. `now` is monotonic time supplied by the caller, so tests can advance it
/// without sleeping. A single cancellable wakeup at `pending.deadline` is sufficient even for a still pointer.
public struct DockRevealState: Sendable {
    public struct Input: Sendable {
        public var pointer: CGPoint
        public var displays: [DockRevealDisplay]
        public var position: DockPosition = .bottom
        public var separateSpaces = true
        public var autoHides = true
        public var dockFrame: CGRect = .zero
        public var holds = DockRevealHolds()
        public var pauseReasons = PauseReasons()

        public init(pointer: CGPoint, displays: [DockRevealDisplay]) {
            self.pointer = pointer
            self.displays = displays
        }
    }

    public enum Action: Sendable, Equatable {
        case reveal(UInt32), hide
    }

    public struct Pending: Sendable, Equatable {
        public let action: Action
        public let deadline: TimeInterval
    }

    public private(set) var displayID: UInt32?
    public private(set) var isRevealed: Bool
    public private(set) var pending: Pending?
    private var wasFullScreen = false

    public init(isRevealed: Bool = false, displayID: UInt32? = nil) {
        self.isRevealed = isRevealed
        self.displayID = displayID
    }

    public mutating func update(_ input: Input, now: TimeInterval, timing: DockRevealTiming) {
        guard !input.pauseReasons.isPaused else {
            pending = nil
            isRevealed = false
            return
        }
        guard let display = currentDisplay(input) else { return }
        // An open menu, popup or drag keeps both the Dock and its display in place.
        if isRevealed, !input.holds.isEmpty {
            pending = nil
            return
        }
        let edge = DockRevealEdge.display(
            at: input.pointer, position: input.position, displays: input.displays, separateSpaces: input.separateSpaces
        )
        if let edge, edge != displayID || !isRevealed {
            schedule(.reveal(edge), delay: timing.revealDelay, now: now)
            if let pending, now >= pending.deadline {
                displayID = edge
                wasFullScreen = input.displays.first { $0.id == edge }?.isFullScreen ?? false
                isRevealed = true
                self.pending = nil
            }
            return
        }
        let stays = (!input.autoHides && !display.isFullScreen)
            || (isRevealed && (edge == displayID || DockAutoHide.isOver(input.pointer, frame: input.dockFrame)))
        if stays {
            pending = nil
        } else if isRevealed {
            schedule(.hide, delay: timing.hideDelay, now: now)
            if let pending, now >= pending.deadline {
                isRevealed = false
                self.pending = nil
            }
        } else {
            pending = nil
        }
    }

    private mutating func currentDisplay(_ input: Input) -> DockRevealDisplay? {
        let needsPrimary = !input.separateSpaces && displayID != input.displays.first?.id
        if needsPrimary || !input.displays.contains(where: { $0.id == displayID }) {
            displayID = input.displays.first?.id
            pending = nil
            isRevealed = false
            wasFullScreen = false
        }
        guard let display = input.displays.first(where: { $0.id == displayID }) else {
            pending = nil
            isRevealed = false
            return nil
        }
        if display.isFullScreen, !wasFullScreen {
            isRevealed = false
            pending = nil
        }
        wasFullScreen = display.isFullScreen
        if !input.autoHides, !display.isFullScreen {
            isRevealed = true
        }
        return display
    }

    private mutating func schedule(_ action: Action, delay: TimeInterval, now: TimeInterval) {
        guard pending?.action != action else { return }
        pending = Pending(action: action, deadline: now + delay)
    }
}
