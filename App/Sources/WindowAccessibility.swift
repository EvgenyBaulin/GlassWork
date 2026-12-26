import AppKit
import ApplicationServices
import GlassWorkCore

/// All synchronous window Accessibility work shares one serial executor. Elements never leave it.
actor WindowAccessibility {
    static let shared = WindowAccessibility()

    struct Window: Sendable {
        let id: UUID
        let app: Int32
        let frame: CGRect?
        let isFullScreen: Bool
        let canMove: Bool
    }

    private var windows: [UUID: FrontWindow] = [:]

    func current(pid: Int32, primaryHeight: Double) -> Window? {
        guard let window = FrontWindow.current(pid: pid, primaryHeight: primaryHeight) else { return nil }
        let id = UUID()
        // Only recent previews can still be placed; bound abandoned requests as focus changes.
        if windows.count >= 8 { windows.removeAll() }
        windows[id] = window
        return Window(id: id, app: pid, frame: window.frame, isFullScreen: window.isFullScreen, canMove: window.canMove)
    }

    /// Only where the window is, for watching a drag: nothing is kept for a later move.
    func frame(pid: Int32, primaryHeight: Double) -> CGRect? {
        guard !Task.isCancelled else { return nil }
        return FrontWindow.current(pid: pid, primaryHeight: primaryHeight)?.frame
    }

    func place(_ snapshot: Window, target: CGRect, visible: CGRect) async -> CGRect? {
        guard let window = windows.removeValue(forKey: snapshot.id) else { return nil }
        let current = await MainActor.run { NSWorkspace.shared.frontmostApplication?.processIdentifier }
        guard current == snapshot.app, !Task.isCancelled else { return nil }
        return window.place(target, in: visible)
    }

    func hasWindows(pid: Int32) -> Bool { DockAppWindows.hasWindows(pid: pid) }
    func hasNewWindow(pid: Int32) -> Bool { DockAppWindows.hasNewWindow(pid: pid) }

    /// Bounds stay in AppKit coordinates. The shared deadline bounds all focused-window reads together.
    func fullScreenFrame(pid: Int32, primaryHeight: Double) -> CGRect? {
        guard !Task.isCancelled,
              let window = FrontWindow.current(pid: pid, primaryHeight: primaryHeight), window.isFullScreen
        else {
            return nil
        }
        return window.frame
    }

    func raise(_ window: DockWindowItem, pid: Int32) async {
        let current = await MainActor.run { NSWorkspace.shared.frontmostApplication?.processIdentifier }
        guard current == pid, !Task.isCancelled else { return }
        DockAppWindows.raise(window, pid: pid)
    }

    func newWindow(pid: Int32) async {
        let current = await MainActor.run { NSWorkspace.shared.frontmostApplication?.processIdentifier }
        guard current == pid, !Task.isCancelled else { return }
        DockAppWindows.newWindow(pid: pid)
    }
}

/// One deadline covers a complete operation, including every attribute and action.
struct AXDeadline {
    let end = ContinuousClock.now + .milliseconds(500)

    func allows(_ element: AXUIElement) -> Bool {
        let remaining = ContinuousClock.now.duration(to: end)
        guard remaining > .zero else { return false }
        let seconds = Double(remaining.components.seconds) + Double(remaining.components.attoseconds) / 1e18
        AXUIElementSetMessagingTimeout(element, Float(min(seconds, 0.1)))
        return true
    }
}
