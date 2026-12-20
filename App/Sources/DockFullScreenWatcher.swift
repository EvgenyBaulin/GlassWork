import AppKit
import GlassWorkCore

/// Tells the Dock whether the front app fills its display, as an app in full screen does. Reads the window
/// list (bounds and owners only, which need no permission) when the Space or the front app changes.
@MainActor
final class DockFullScreenWatcher {
    private let onChange: (Set<UInt32>) -> Void
    private var observers: [NSObjectProtocol] = []
    private var recheck: Task<Void, Never>?
    private var focusedCheck: Task<Void, Never>?
    private var focusedDisplay: (pid: Int32, id: UInt32)?

    init(onChange: @escaping (Set<UInt32>) -> Void) {
        self.onChange = onChange
    }

    func start() {
        guard observers.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        let names = [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification]
        observers = names.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
        }
        refresh()
    }

    func stop() {
        observers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        observers = []
        recheck?.cancel()
        recheck = nil
        focusedCheck?.cancel()
        focusedCheck = nil
        focusedDisplay = nil
    }

    /// Full-screen transitions publish their Space before the window reaches its final bounds. Retry through
    /// the transition, then stop polling until another Space, activation or display change.
    func refresh() {
        guard !observers.isEmpty else { return }
        check()
        recheck?.cancel()
        recheck = Task { [weak self] in
            for delay in [200, 400, 800] {
                try? await Task.sleep(for: .milliseconds(delay))
                guard !Task.isCancelled else { return }
                self?.check()
            }
        }
    }

    private func check() {
        focusedCheck?.cancel()
        let screens = NSScreen.screens
        guard let primary = screens.first,
              let front = NSWorkspace.shared.frontmostApplication
        else {
            onChange([])
            return
        }
        let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
        let windows = (info as? [[String: Any]] ?? []).compactMap { entry -> DockFullScreen.Window? in
            guard let pid = entry[kCGWindowOwnerPID as String] as? Int32,
                  let layer = entry[kCGWindowLayer as String] as? Int,
                  let bounds = entry[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds)
            else { return nil }
            return DockFullScreen.Window(
                pid: pid, layer: layer, bounds: rect, alpha: entry[kCGWindowAlpha as String] as? Double ?? 1
            )
        }
        // AppKit screens can be left of or above the primary display; CG bounds count down from its top.
        let covered = Set(screens.filter {
            DockFullScreen.coversDisplay(
                windows, screen: ScreenSpace.flipped($0.frame, primaryHeight: primary.frame.height)
            )
        }.map(\.dockDisplayID))
        let pid = front.processIdentifier
        var immediate = covered
        if let focusedDisplay, focusedDisplay.pid == pid { immediate.insert(focusedDisplay.id) }
        onChange(immediate)
        guard Accessibility.isTrusted else { return }
        let displays = screens.map { DockRevealDisplay(id: $0.dockDisplayID, frame: $0.frame) }
        let primaryHeight = primary.frame.height
        focusedCheck = Task { [weak self] in
            let focused = await WindowAccessibility.shared.fullScreenFrame(pid: pid, primaryHeight: primaryHeight)
            guard !Task.isCancelled, NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
                  let self else { return }
            var result = covered
            focusedDisplay = nil
            for display in displays where DockFullScreen.containsFullScreenWindow(focused, screen: display.frame) {
                result.insert(display.id)
                focusedDisplay = (pid, display.id)
            }
            onChange(result)
        }
    }
}
