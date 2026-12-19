import AppKit
import ApplicationServices
import GlassWorkCore

/// The windows of a running app for the Dock's menu: listing them, raising one, and opening a new one.
///
/// Titles come from the window server and need Screen Recording; without it the menu numbers the windows.
/// Raising and "New Window" go through Accessibility and are offered only when it is granted.
enum DockAppWindows {
    /// Per Accessibility read. Set on the app's root element, it holds for every element under it.
    private static let timeout: Float = 0.1
    /// The app's menu, File and Edit come after the Apple menu, and ⌘N lives in File.
    private static let menuBarItemsSearched = 4

    private static func appElement(pid: Int32) -> AXUIElement {
        let root = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(root, timeout)
        return root
    }

    static func list(pid: Int32) -> [DockWindowItem] {
        let info = CGWindowListCopyWindowInfo(
            [.optionAll, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]]
        let raw = (info ?? []).compactMap { entry -> DockWindows.Raw? in
            guard let id = entry[kCGWindowNumber as String] as? Int,
                  let owner = entry[kCGWindowOwnerPID as String] as? Int32,
                  let layer = entry[kCGWindowLayer as String] as? Int,
                  let bounds = (entry[kCGWindowBounds as String] as? NSDictionary)
                      .flatMap({ CGRect(dictionaryRepresentation: $0 as CFDictionary) })
            else { return nil }
            return DockWindows.Raw(
                id: id,
                pid: owner,
                layer: layer,
                bounds: bounds,
                title: entry[kCGWindowName as String] as? String,
                alpha: entry[kCGWindowAlpha as String] as? Double ?? 1
            )
        }
        return DockWindows.items(from: raw, pid: pid)
    }

    /// Accessibility includes minimized windows that the window server may omit. Reuses existing permission.
    static func hasWindows(pid: Int32) -> Bool {
        if AXIsProcessTrusted(),
           let windows = value(appElement(pid: pid), "AXWindows", deadline: AXDeadline()) as? [AXUIElement]
        {
            return !windows.isEmpty
        }
        return !list(pid: pid).isEmpty
    }

    /// Brings the window forward. Without Accessibility, or when it cannot be found, only the app comes forward.
    static func raise(_ window: DockWindowItem, pid: Int32) {
        let deadline = AXDeadline()
        guard AXIsProcessTrusted() else { return }
        let root = appElement(pid: pid)
        let windows = elements(root, "AXWindows", deadline: deadline)
        var described: [DockWindows.Element] = []
        for element in windows {
            guard deadline.allows(element) else { return }
            described.append(DockWindows.Element(
                title: string(element, "AXTitle", deadline: deadline),
                frame: frame(of: element, deadline: deadline),
                minimized: (value(element, "AXMinimized", deadline: deadline) as? Bool) == true
            ))
        }
        let siblings = list(pid: pid)
        guard let index = DockWindows.match(window, among: siblings, in: described),
              deadline.allows(windows[index]) else { return }
        if DockWindows.needsRestore(described[index]) {
            AXUIElementSetAttributeValue(windows[index], "AXMinimized" as CFString, kCFBooleanFalse)
        }
        guard deadline.allows(windows[index]) else { return }
        AXUIElementPerformAction(windows[index], "AXRaise" as CFString)
    }

    /// The menu item that ⌘N chooses, if the app has one and it can be used now. Looks at the first few menus only,
    /// and gives up when the time budget is spent, so an app that does not answer cannot hold the caller for long.
    private static func newWindowItem(pid: Int32, deadline: AXDeadline) -> AXUIElement? {
        guard AXIsProcessTrusted() else { return nil }
        let root = appElement(pid: pid)
        guard let bar = element(root, "AXMenuBar", deadline: deadline) else { return nil }
        for barItem in elements(bar, "AXChildren", deadline: deadline).prefix(menuBarItemsSearched) {
            for menu in elements(barItem, "AXChildren", deadline: deadline) {
                for item in elements(menu, "AXChildren", deadline: deadline) {
                    guard ContinuousClock.now < deadline.end else { return nil }
                    if DockWindows.isCommandN(
                        character: string(item, "AXMenuItemCmdChar", deadline: deadline),
                        modifiers: (value(item, "AXMenuItemCmdModifiers", deadline: deadline) as? NSNumber)?.intValue
                    ), (value(item, "AXEnabled", deadline: deadline) as? Bool) != false {
                        return item
                    }
                }
            }
            guard ContinuousClock.now < deadline.end else { return nil }
        }
        return nil
    }

    static func hasNewWindow(pid: Int32) -> Bool {
        newWindowItem(pid: pid, deadline: AXDeadline()) != nil
    }

    /// Brings the app forward and presses the menu item ⌘N would. Pressing it is the same as the keystroke, and it
    /// cannot land in another app if the activation is slow.
    static func newWindow(pid: Int32) {
        let deadline = AXDeadline()
        guard let item = newWindowItem(pid: pid, deadline: deadline), deadline.allows(item) else { return }
        AXUIElementPerformAction(item, "AXPress" as CFString)
    }

    private static func frame(of element: AXUIElement, deadline: AXDeadline) -> CGRect {
        var origin = CGPoint.zero
        var size = CGSize.zero
        if let position = axValue(element, "AXPosition", deadline: deadline) {
            AXValueGetValue(position, .cgPoint, &origin)
        }
        if let extent = axValue(element, "AXSize", deadline: deadline) {
            AXValueGetValue(extent, .cgSize, &size)
        }
        return CGRect(origin: origin, size: size)
    }

    private static func value(_ element: AXUIElement, _ name: String, deadline: AXDeadline) -> AnyObject? {
        guard deadline.allows(element) else { return nil }
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &result) == .success else { return nil }
        return result
    }

    private static func element(_ element: AXUIElement, _ name: String, deadline: AXDeadline) -> AXUIElement? {
        guard let found = value(element, name, deadline: deadline),
              CFGetTypeID(found) == AXUIElementGetTypeID() else { return nil }
        return unsafeDowncast(found, to: AXUIElement.self)
    }

    private static func axValue(_ element: AXUIElement, _ name: String, deadline: AXDeadline) -> AXValue? {
        guard let found = value(element, name, deadline: deadline),
              CFGetTypeID(found) == AXValueGetTypeID() else { return nil }
        return unsafeDowncast(found, to: AXValue.self)
    }

    private static func string(_ element: AXUIElement, _ name: String, deadline: AXDeadline) -> String? {
        value(element, name, deadline: deadline) as? String
    }

    private static func elements(_ element: AXUIElement, _ name: String, deadline: AXDeadline) -> [AXUIElement] {
        (value(element, name, deadline: deadline) as? [AXUIElement]) ?? []
    }
}
