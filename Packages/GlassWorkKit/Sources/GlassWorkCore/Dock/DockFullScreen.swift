import CoreGraphics
import Foundation

/// Whether the front app fills the Dock's screen, as an app in full screen does. Pure: the window list comes in.
public enum DockFullScreen {
    /// One on-screen window, in the window server's top-left coordinates.
    public struct Window: Sendable, Equatable {
        public let pid: Int32
        public let layer: Int
        public let bounds: CGRect
        public let alpha: Double

        public init(pid: Int32, layer: Int, bounds: CGRect, alpha: Double = 1) {
            self.pid = pid
            self.layer = layer
            self.bounds = bounds
            self.alpha = alpha
        }
    }

    /// A normal window of the front app that covers the whole screen, menu bar included. A zoomed window leaves the
    /// menu bar out, so it does not count.
    public static func covers(_ windows: [Window], screen: CGRect, frontPID: Int32) -> Bool {
        windows.contains { window in
            window.pid == frontPID && window.layer == 0 && window.alpha > 0
                && abs(window.bounds.minX - screen.minX) < 1 && abs(window.bounds.minY - screen.minY) < 1
                && abs(window.bounds.width - screen.width) < 1 && abs(window.bounds.height - screen.height) < 1
        }
    }

    /// Window-server order is front to back. Each display has its own front app even when keyboard focus is on
    /// another display. A dialog of the full-screen app must not make its full-screen backdrop disappear.
    public static func coversDisplay(_ windows: [Window], screen: CGRect) -> Bool {
        guard let front = windows.first(where: { window in
            window.layer == 0 && window.alpha > 0 && !window.bounds.isEmpty
                && screen.contains(CGPoint(x: window.bounds.midX, y: window.bounds.midY))
        }) else { return false }
        return covers(windows, screen: screen, frontPID: front.pid) || isSplitView(windows, screen: screen)
    }

    /// Split View has two front windows with full-height bounds and a narrow divider. Ordinary tiled windows
    /// leave the menu bar uncovered. A dialog of either tile may cover the pair; an unrelated front app may not.
    private static func isSplitView(_ windows: [Window], screen: CGRect) -> Bool {
        let visible = windows.filter {
            $0.layer == 0 && $0.alpha > 0 && !$0.bounds.isEmpty
                && screen.contains(CGPoint(x: $0.bounds.midX, y: $0.bounds.midY))
        }
        guard let owner = visible.first?.pid else { return false }
        let front = visible.filter {
            abs($0.bounds.minY - screen.minY) < 1 && abs($0.bounds.maxY - screen.maxY) < 1
        }.prefix(2).sorted { $0.bounds.minX < $1.bounds.minX }
        guard front.count == 2, front.contains(where: { $0.pid == owner }) else { return false }
        let left = front[0].bounds
        let right = front[1].bounds
        let gap = right.minX - left.maxX
        return abs(left.minX - screen.minX) < 1 && abs(right.maxX - screen.maxX) < 1
            && gap >= 0 && gap <= 24
    }

    /// A focused window explicitly marked full screen by Accessibility belongs to the display containing its
    /// center. Both frames must use the same coordinate system.
    public static func containsFullScreenWindow(_ frame: CGRect?, screen: CGRect) -> Bool {
        guard let frame, !frame.isEmpty else { return false }
        return screen.contains(CGPoint(x: frame.midX, y: frame.midY))
    }
}
