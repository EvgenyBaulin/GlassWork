import AppKit
import ApplicationServices
import GlassWorkCore

/// Reads other apps' menu bar items through Accessibility, and presses one.
///
/// Every call blocks on other processes, so callers run it off the main thread. A short messaging timeout keeps
/// one hung app from stalling the rest.
enum MenuBarInventory {
    struct App: Sendable {
        var pid: Int32
        var name: String
        var bundleID: String?
    }

    private static let timeout: Float = 0.1

    /// The apps worth asking: everything but this app and the ones that can have no menu bar item.
    @MainActor
    static func runningApps() -> [App] {
        let own = ProcessInfo.processInfo.processIdentifier
        return NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy != .prohibited && $0.processIdentifier != own && !$0.isTerminated }
            .map {
                App(
                    pid: $0.processIdentifier,
                    name: MenuBarEntry.appName(
                        $0.localizedName ?? $0.bundleIdentifier ?? "",
                        bundleID: $0.bundleIdentifier
                    ),
                    bundleID: $0.bundleIdentifier
                )
            }
    }

    /// All the items, asked of the apps side by side so the wait is that of the slowest one.
    static func read(_ apps: [App]) async -> [MenuBarEntry] {
        await withTaskGroup(of: [MenuBarEntry].self) { group in
            for app in apps {
                group.addTask { items(of: app) }
            }
            var all: [MenuBarEntry] = []
            for await found in group {
                all += found
            }
            return all
        }
    }

    /// Presses the item again by its place in the app's bar. False when it is gone or the app refuses.
    static func press(_ entry: MenuBarEntry) -> Bool {
        let app = application(entry.pid)
        guard let elements = itemElements(of: app), elements.indices.contains(entry.index) else { return false }
        let element = elements[entry.index]
        // The bar may have changed since it was read: only press what still looks like the same item.
        let owner = App(pid: entry.pid, name: entry.appName, bundleID: entry.bundleID)
        guard let found = makeEntry(element, owner, index: entry.index), found.title == entry.title else {
            return false
        }
        return AXUIElementPerformAction(element, "AXPress" as CFString) == .success
    }

    private static func application(_ pid: Int32) -> AXUIElement {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, timeout)
        return app
    }

    private static func children(of element: AXUIElement) -> [AXUIElement] {
        AXUIElementSetMessagingTimeout(element, timeout)
        return value(element, "AXChildren") as? [AXUIElement] ?? []
    }

    /// The app's items in the order it lists them. On macOS 27 the menu bar's own items (the clock, Control
    /// Center) each sit in a group of their own: the item inside is the one with a name and an identifier.
    private static func itemElements(of app: AXUIElement) -> [AXUIElement]? {
        guard let bar = value(app, "AXExtrasMenuBar"), CFGetTypeID(bar) == AXUIElementGetTypeID() else { return nil }
        let barElement = unsafeDowncast(bar as AnyObject, to: AXUIElement.self)
        return children(of: barElement).flatMap { child -> [AXUIElement] in
            guard role(child) != menuBarItemRole else { return [child] }
            let inner = menuBarItems(below: child, depth: 3)
            return inner.isEmpty ? [child] : inner
        }
    }

    private static let menuBarItemRole = "AXMenuBarItem"

    /// The menu bar items inside a group, not looking into an item.
    private static func menuBarItems(below element: AXUIElement, depth: Int) -> [AXUIElement] {
        guard depth > 0 else { return [] }
        return children(of: element).flatMap { child -> [AXUIElement] in
            role(child) == menuBarItemRole ? [child] : menuBarItems(below: child, depth: depth - 1)
        }
    }

    private static func role(_ element: AXUIElement) -> String? {
        AXUIElementSetMessagingTimeout(element, timeout)
        return value(element, "AXRole") as? String
    }

    private static func items(of app: App) -> [MenuBarEntry] {
        guard let elements = itemElements(of: application(app.pid)) else { return [] }
        return elements.enumerated().compactMap { makeEntry($1, app, index: $0) }
    }

    /// What an element says about itself. A group that says nothing is named by the first element inside it that
    /// does, as macOS 27's own groups are.
    private struct Description {
        var title: String?
        var description: String?
        var help: String?
        var value: String?
        var identifier: String?

        var saysNothing: Bool {
            MenuBarEntry.label(title: title, description: description, help: help) == nil && identifier == nil
        }
    }

    private static func describe(_ element: AXUIElement, depth: Int) -> Description {
        let own = Description(
            title: value(element, "AXTitle") as? String,
            description: value(element, "AXDescription") as? String,
            help: value(element, "AXHelp") as? String,
            value: value(element, "AXValue") as? String,
            identifier: value(element, "AXIdentifier") as? String
        )
        guard own.saysNothing, depth > 0 else { return own }
        for child in children(of: element) {
            let inner = describe(child, depth: depth - 1)
            if !inner.saysNothing {
                return inner
            }
        }
        return own
    }

    /// Collapsed on macOS 27, an item the menu bar left out has no position: it is still listed, with none.
    private static func makeEntry(_ element: AXUIElement, _ app: App, index: Int) -> MenuBarEntry? {
        AXUIElementSetMessagingTimeout(element, timeout)
        let position = point(element, "AXPosition")
        let size = size(element, "AXSize")
        // An item speaks for itself; only a group that stands in for one is named by what is inside it.
        let said = describe(element, depth: role(element) == menuBarItemRole ? 0 : 3)
        let title = MenuBarEntry.label(
            title: said.title,
            description: said.description,
            help: said.help,
            identifier: said.identifier
        )
        let isPlaced = position != nil && (size?.width ?? 0) > 0
        var entry = MenuBarEntry(
            pid: app.pid,
            index: index,
            appName: app.name,
            title: title,
            minX: isPlaced ? Double(position?.x ?? 0) : -.infinity,
            width: isPlaced ? Double(size?.width ?? 0) : 0
        )
        entry.minY = Double(position?.y ?? 0)
        entry.height = Double(size?.height ?? 0)
        entry.bundleID = app.bundleID
        entry.identifier = said.identifier
        entry.status = MenuBarEntry.status([said.title, said.description, said.help, said.value])
        return entry
    }

    private static func value(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &result) == .success else { return nil }
        return result
    }

    private static func point(_ element: AXUIElement, _ attribute: String) -> CGPoint? {
        guard let raw = value(element, attribute), CFGetTypeID(raw) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero
        return AXValueGetValue(unsafeDowncast(raw as AnyObject, to: AXValue.self), .cgPoint, &point) ? point : nil
    }

    private static func size(_ element: AXUIElement, _ attribute: String) -> CGSize? {
        guard let raw = value(element, attribute), CFGetTypeID(raw) == AXValueGetTypeID() else { return nil }
        var size = CGSize.zero
        return AXValueGetValue(unsafeDowncast(raw as AnyObject, to: AXValue.self), .cgSize, &size) ? size : nil
    }
}
