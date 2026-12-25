import AppKit

/// Tells a Dock that can hide or change display when the pointer moves or a menu opens.
///
/// Mouse monitors need no permission, and exist only while `DockAutoHide.needsPointer` says so. Moves over the app's
/// own windows
/// reach only the local one and moves over any other app only the global one.
@MainActor
final class DockPointerWatcher {
    /// A context menu lies outside the Dock's window, and the Dock must not slide out from under it.
    private(set) var isMenuOpen = false
    private(set) var isDragging = false
    private var menuDepth = 0
    private var monitors: [Any] = []
    private var observers: [NSObjectProtocol] = []
    private let onChange: () -> Void

    init(onChange: @escaping () -> Void) {
        self.onChange = onChange
    }

    var isWatching: Bool {
        !monitors.isEmpty
    }

    func start() {
        guard !isWatching else { return }
        let moves: NSEvent.EventTypeMask = [
            .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
            .leftMouseUp, .rightMouseUp, .otherMouseUp,
        ]
        if let outside = NSEvent.addGlobalMonitorForEvents(matching: moves, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.pointerChanged(event) }
        }) {
            monitors.append(outside)
        }
        if let inside = NSEvent.addLocalMonitorForEvents(matching: moves, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.pointerChanged(event) }
            return event
        }) {
            monitors.append(inside)
        }
        let names = [NSMenu.didBeginTrackingNotification, NSMenu.didEndTrackingNotification]
        observers = names.map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let isOpen = note.name == NSMenu.didBeginTrackingNotification
                MainActor.assumeIsolated {
                    guard let watcher = self else { return }
                    watcher.menuDepth = max(0, watcher.menuDepth + (isOpen ? 1 : -1))
                    watcher.isMenuOpen = watcher.menuDepth > 0
                    watcher.onChange()
                }
            }
        }
    }

    private func pointerChanged(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDragged, .rightMouseDragged, .otherMouseDragged: isDragging = true
        case .leftMouseUp, .rightMouseUp, .otherMouseUp: isDragging = false
        default:
            if NSEvent.pressedMouseButtons == 0 { isDragging = false }
        }
        onChange()
    }

    func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        isMenuOpen = false
        isDragging = false
        menuDepth = 0
    }
}
