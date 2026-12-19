/// The sections retained by the main window, including features hidden for release.
public enum MainSection: String, CaseIterable, Identifiable, Sendable {
    case overview, apps, updates, clipboard, windowTiles, networkProtection, unlock, menuBar, widgets, dock, settings

    public var id: String {
        rawValue
    }

    /// Unlock stays hidden for 1.0 until its method and risks are settled.
    public static let unlockEnabled = false

    public static var availableCases: [Self] {
        allCases.filter { $0 != .unlock || unlockEnabled }
    }
}

/// Where the main window is: a section, and something inside it such as one app.
public struct MainRoute: Hashable, Sendable {
    public struct Item: Hashable, Sendable {
        public let id: String
        public let title: String

        public init(id: String, title: String) {
            self.id = id
            self.title = title
        }
    }

    public var section: MainSection
    public var item: Item?

    public init(section: MainSection, item: Item? = nil) {
        self.section = section
        self.item = item
    }

    /// Hidden destinations fall back before they can enter navigation history.
    public var availableRoute: Self {
        guard section != .unlock || MainSection.unlockEnabled else { return Self(section: .overview) }
        return self
    }
}
