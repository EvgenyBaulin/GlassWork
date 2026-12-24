import AppKit
import ApplicationServices
import GlassWorkCore

extension Notification.Name {
    /// An app's windows were minimised, restored or closed. The process id is under "pid".
    static let dockWindowsChanged = Notification.Name("GWDockWindowsChanged")
}

/// Runs on the main run loop. The process id travels in the context pointer, so nothing has to be kept alive.
private func dockWindowsChanged(_: AXObserver, _: AXUIElement, _: CFString, _ context: UnsafeMutableRawPointer?) {
    let pid = Int32(truncatingIfNeeded: Int(bitPattern: context))
    NotificationCenter.default.post(name: .dockWindowsChanged, object: nil, userInfo: ["pid": pid])
}

/// The Accessibility side of minimised windows, off the main thread: a hung app only makes this actor wait, and
/// only until the deadline. Elements and observers never leave it.
actor DockWindowObserver {
    private struct Known {
        let id: Int
        let element: AXUIElement
    }

    private var observers: [Int32: AXObserver] = [:]
    private var known: [Int32: [Known]] = [:]
    private var lastID = 0

    /// The app's minimised windows, or nil when it did not answer in time.
    func scan(pid: Int32, app: DockApp) -> [DockMinimizedWindow]? {
        attach(pid)
        guard let found = DockMinimizedScan.read(Windows(pid: pid)) else { return nil }
        let previous = known[pid] ?? []
        var next: [Known] = []
        var windows: [DockMinimizedWindow] = []
        for item in found {
            let id: Int
            if let old = previous.first(where: { CFEqual($0.element, item.window) }) {
                id = old.id
            } else {
                lastID += 1
                id = lastID
                watchClosing(item.window, pid: pid)
            }
            next.append(Known(id: id, element: item.window))
            windows.append(DockMinimizedWindow(id: id, pid: pid, app: app, title: item.title, frame: item.frame))
        }
        known[pid] = next
        return windows
    }

    func restore(pid: Int32, id: Int) {
        guard let element = element(pid: pid, id: id) else { return }
        let deadline = AXDeadline()
        guard deadline.allows(element) else { return }
        AXUIElementSetAttributeValue(element, "AXMinimized" as CFString, kCFBooleanFalse)
        guard deadline.allows(element) else { return }
        AXUIElementPerformAction(element, "AXRaise" as CFString)
    }

    /// Presses the window's close button. A window that stays, usually to ask about saving, is brought back so the
    /// question can be seen.
    func close(pid: Int32, id: Int) async -> Bool {
        guard let element = element(pid: pid, id: id), press("AXCloseButton", of: element) else { return false }
        try? await Task.sleep(for: .milliseconds(500))
        let deadline = AXDeadline()
        guard deadline.allows(element) else { return false }
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(element, "AXMinimized" as CFString, &value)
        return error == .success && value as? Bool == true
    }

    func detach(pid: Int32) {
        known[pid] = nil
        guard let observer = observers.removeValue(forKey: pid) else { return }
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
    }

    func detachAll() {
        Set(observers.keys).union(known.keys).forEach { detach(pid: $0) }
    }

    private func element(pid: Int32, id: Int) -> AXUIElement? {
        known[pid]?.first { $0.id == id }?.element
    }

    private func press(_ button: String, of window: AXUIElement) -> Bool {
        let deadline = AXDeadline()
        guard deadline.allows(window) else { return false }
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, button as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID()
        else { return false }
        let element = unsafeDowncast(value, to: AXUIElement.self)
        guard deadline.allows(element) else { return false }
        return AXUIElementPerformAction(element, "AXPress" as CFString) == .success
    }

    /// Asks to be told when windows are minimised or restored. An app that does not answer is tried again at the
    /// next scan.
    private func attach(_ pid: Int32) {
        guard observers[pid] == nil else { return }
        var created: AXObserver?
        guard AXObserverCreate(pid, dockWindowsChanged, &created) == .success, let observer = created else { return }
        let root = AXUIElementCreateApplication(pid)
        let deadline = AXDeadline()
        for name in ["AXWindowMiniaturized", "AXWindowDeminiaturized"] {
            guard deadline.allows(root),
                  AXObserverAddNotification(observer, root, name as CFString, UnsafeMutableRawPointer(
                      bitPattern: Int(pid)
                  )) != .cannotComplete
            else { return }
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        observers[pid] = observer
    }

    private func watchClosing(_ window: AXUIElement, pid: Int32) {
        guard let observer = observers[pid], AXDeadline().allows(window) else { return }
        AXObserverAddNotification(
            observer, window, "AXUIElementDestroyed" as CFString, UnsafeMutableRawPointer(bitPattern: Int(pid))
        )
    }

    /// One app's windows.
    private struct Windows: DockWindowSource {
        let root: AXUIElement

        init(pid: Int32) {
            root = AXUIElementCreateApplication(pid)
        }

        func windows() throws(DockWindowTimeout) -> [AXUIElement] {
            try value(root, "AXWindows") as? [AXUIElement] ?? []
        }

        func isMinimized(_ window: AXUIElement) throws(DockWindowTimeout) -> Bool {
            try value(window, "AXMinimized") as? Bool ?? false
        }

        func title(of window: AXUIElement) throws(DockWindowTimeout) -> String? {
            try value(window, "AXTitle") as? String
        }

        func frame(of window: AXUIElement) throws(DockWindowTimeout) -> CGRect {
            var origin = CGPoint.zero
            var size = CGSize.zero
            if let position = try value(window, "AXPosition"), CFGetTypeID(position) == AXValueGetTypeID() {
                AXValueGetValue(unsafeDowncast(position, to: AXValue.self), .cgPoint, &origin)
            }
            if let extent = try value(window, "AXSize"), CFGetTypeID(extent) == AXValueGetTypeID() {
                AXValueGetValue(unsafeDowncast(extent, to: AXValue.self), .cgSize, &size)
            }
            return CGRect(origin: origin, size: size)
        }

        /// Each read has its own deadline: one for the whole app made apps with many windows time out every time.
        private func value(_ element: AXUIElement, _ name: String) throws(DockWindowTimeout) -> AnyObject? {
            guard AXDeadline().allows(element) else { throw DockWindowTimeout() }
            var result: CFTypeRef?
            let error = AXUIElementCopyAttributeValue(element, name as CFString, &result)
            if error == .cannotComplete {
                throw DockWindowTimeout()
            }
            return error == .success ? result : nil
        }
    }
}
