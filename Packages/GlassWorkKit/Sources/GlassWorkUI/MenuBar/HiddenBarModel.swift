import AppKit
import GlassWorkCore
import Observation

/// What the Hidden Bar and its Settings lists can ask the app to do.
@MainActor
public struct HiddenBarActions {
    /// Opens the item's own menu where the item is in the menu bar.
    public var press: (HiddenBarItem) -> Void = { _ in }
    public var move: (HiddenBarItem, MenuBarSection) -> Void = { _, _ in }
    public var openSearch: () -> Void = {}
    public var openSettings: () -> Void = {}
    /// The page of System Settings where macOS's own items are turned off for good.
    public var openMenuBarSettings: () -> Void = {}
    public var openPermission: (Permission) -> Void = { _ in }
    /// Puts the separator right next to the GlassWork icon, so everything left of it is hidden.
    public var hideEverything: () -> Void = {}
    public var showBar: () -> Void = {}
    public var refresh: () -> Void = {}
    public var turnOnAlwaysHidden: () -> Void = {}

    public init() {}
}

/// The items of the menu bar by section, the pictures taken of them and what is allowed. One model serves the
/// Hidden Bar and the Settings lists, so a move in one shows in the other.
@MainActor
@Observable
public final class HiddenBarModel {
    public var hasAccessibility: Bool
    public var hasScreenRecording: Bool
    public var hasAlwaysHidden: Bool
    /// Option held when the bar opened: the always-hidden items show in a second row.
    public var showsAlwaysHidden = false
    public var isLoading = false
    /// The item being opened or moved: it is dimmed until that is done.
    public var busyItem: String?
    public var items: [HiddenBarItem]
    /// Pictures of the items as the menu bar draws them, by `HiddenBarItem.pictureKey`.
    public var pictures: [String: NSImage]
    /// What went wrong last, in words for the person: a move macOS did not take.
    public var message: String?
    /// Set when the items do not fit on the screen: the rows scroll sideways within this width.
    public var maxRowWidth: CGFloat?
    /// Set by the Hidden Bar's settings button: the Menu Bar section opens on the Hidden Bar tab.
    public var wantsSettings = false
    @ObservationIgnored public var actions: HiddenBarActions
    @ObservationIgnored public var icon: (HiddenBarItem) -> NSImage?

    public init(
        items: [HiddenBarItem] = [],
        hasAccessibility: Bool = true,
        hasScreenRecording: Bool = false,
        hasAlwaysHidden: Bool = false,
        pictures: [String: NSImage] = [:],
        actions: HiddenBarActions = HiddenBarActions(),
        icon: @escaping (HiddenBarItem) -> NSImage? = { _ in nil }
    ) {
        self.items = items
        self.hasAccessibility = hasAccessibility
        self.hasScreenRecording = hasScreenRecording
        self.hasAlwaysHidden = hasAlwaysHidden
        self.pictures = pictures
        self.actions = actions
        self.icon = icon
    }

    public func items(in section: MenuBarSection) -> [HiddenBarItem] {
        HiddenBarItems.section(items, section)
    }

    public func item(_ id: String) -> HiddenBarItem? {
        items.first { $0.id == id }
    }

    /// Without Screen Recording, or before a picture is taken, an item shows its app's icon and name.
    public func picture(of item: HiddenBarItem) -> NSImage? {
        hasScreenRecording ? pictures[item.pictureKey] : nil
    }

    /// The sections an item can be sent to from its menu.
    public var sections: [MenuBarSection] {
        hasAlwaysHidden ? [.visible, .hidden, .alwaysHidden] : [.visible, .hidden]
    }

    public static func title(_ section: MenuBarSection) -> String {
        switch section {
        case .visible: loc("Keep in menu bar")
        case .hidden: loc("Hidden icons")
        case .alwaysHidden: loc("Always hidden")
        }
    }
}
