import AppKit
import CoreGraphics
import GlassWorkCore

/// Moves a menu bar item the way a person does: holding ⌘ and dragging it. macOS offers no other way to move
/// another app's item. Posting events needs Accessibility; the pointer is put back where it was.
@MainActor
enum MenuBarMover {
    private static let steps = 14

    static func commandDrag(from start: CGPoint, to end: CGPoint) async {
        let source = CGEventSource(stateID: .hidSystemState)
        let resting = currentPointer()
        post(.flagsChanged, at: start, source: source, command: true)
        post(.mouseMoved, at: start, source: source, command: true)
        try? await Task.sleep(for: .milliseconds(40))
        post(.leftMouseDown, at: start, source: source, command: true)
        // The menu bar starts a move only after the button has been held a moment.
        try? await Task.sleep(for: .milliseconds(120))
        for point in HiddenBarMove.path(from: start, to: end, steps: steps) {
            post(.leftMouseDragged, at: point, source: source, command: true)
            try? await Task.sleep(for: .milliseconds(16))
        }
        try? await Task.sleep(for: .milliseconds(120))
        post(.leftMouseUp, at: end, source: source, command: true)
        try? await Task.sleep(for: .milliseconds(40))
        post(.flagsChanged, at: end, source: source, command: false)
        CGWarpMouseCursorPosition(resting)
    }

    /// A plain click, for an item that does not answer AXPress.
    static func click(at point: CGPoint) async {
        let source = CGEventSource(stateID: .hidSystemState)
        let resting = currentPointer()
        post(.mouseMoved, at: point, source: source, command: false)
        try? await Task.sleep(for: .milliseconds(30))
        post(.leftMouseDown, at: point, source: source, command: false)
        try? await Task.sleep(for: .milliseconds(30))
        post(.leftMouseUp, at: point, source: source, command: false)
        try? await Task.sleep(for: .milliseconds(30))
        CGWarpMouseCursorPosition(resting)
    }

    private static func post(_ type: CGEventType, at point: CGPoint, source: CGEventSource?, command: Bool) {
        let event: CGEvent? = if type == .flagsChanged {
            CGEvent(keyboardEventSource: source, virtualKey: 0x37, keyDown: command)
        } else {
            CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: .left)
        }
        guard let event else { return }
        if type == .flagsChanged {
            event.type = .flagsChanged
        }
        event.flags = command ? .maskCommand : []
        event.post(tap: .cghidEventTap)
    }

    /// The pointer in the top-left coordinates events use.
    private static func currentPointer() -> CGPoint {
        CGEvent(source: nil)?.location ?? .zero
    }
}

/// Converts AppKit's bottom-left screen coordinates to the top-left ones of events and Accessibility. The
/// same formula converts back.
@MainActor
enum MenuBarSpace {
    static func flipped(_ rect: CGRect) -> CGRect {
        let height = NSScreen.screens.first?.frame.height ?? 0
        return CGRect(x: rect.minX, y: height - rect.maxY, width: rect.width, height: rect.height)
    }
}
