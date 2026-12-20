import Foundation

/// A running app as macOS reports it, reduced to what the Dock's running section needs.
public struct DockRunningInfo: Sendable, Equatable {
    public var app: DockApp
    public var bundleID: String?
    /// Only apps with a Dock icon of their own count: agents and background helpers never get a tile.
    public var isRegular: Bool
    public var launchDate: Date?

    public init(app: DockApp, bundleID: String? = nil, isRegular: Bool = true, launchDate: Date? = nil) {
        self.app = app
        self.bundleID = bundleID
        self.isRegular = isRegular
        self.launchDate = launchDate
    }
}

/// The apps that are running and not pinned, between the pinned apps and the widgets. Pure, so it is testable.
public enum DockRunningSection {
    /// Regular apps in launch order, without the ones already in the Dock.
    ///
    /// The order only depends on when each app started, so it stays put while apps come and go around it.
    /// An app whose launch time is unknown goes after the others, in the order macOS listed it.
    ///
    /// - Parameter pinnedBundleIDs: Bundle identifiers of the pinned apps, for those whose path differs.
    public static func visible(
        _ running: [DockRunningInfo],
        pinned: [DockApp],
        pinnedBundleIDs: Set<String> = []
    ) -> [DockApp] {
        let pinnedKeys = Set(pinned.map { DockRunningApps.normalized($0.path) })
        var seen = Set<String>()
        let candidates = running.enumerated().filter { _, info in
            guard info.isRegular, !info.app.isFinder else { return false }
            let key = DockRunningApps.normalized(info.app.path)
            if pinnedKeys.contains(key) || info.bundleID.map(pinnedBundleIDs.contains) == true {
                return false
            }
            return seen.insert(key).inserted
        }
        return candidates.sorted { lhs, rhs in
            switch (lhs.element.launchDate, rhs.element.launchDate) {
            case let (left?, right?) where left != right: left < right
            case (_?, nil): true
            case (nil, _?): false
            default: lhs.offset < rhs.offset
            }
        }.map(\.element.app)
    }

    /// The same list, with what is in the Dock's own recents left out when it is on show anyway.
    public static func without(_ apps: [DockApp], shown: [DockApp]) -> [DockApp] {
        let keys = Set(shown.map { DockRunningApps.normalized($0.path) })
        return apps.filter { !keys.contains(DockRunningApps.normalized($0.path)) }
    }
}

/// The modifier keys held during a click on an app tile.
public struct DockClickModifiers: OptionSet, Sendable {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    public static let option = DockClickModifiers(rawValue: 1)
    public static let command = DockClickModifiers(rawValue: 2)
}

/// What a click on an app tile does, by the keys held. Follows the system Dock.
public enum DockClickAction: Sendable, Equatable {
    /// Starts the app, or brings it forward, shows it again if hidden and reopens its window.
    case open
    /// Brings the app forward and hides the app that was in front.
    case openHidingFront
    /// ⌥ on the app that is in front: it hides itself.
    case hide
    case hideOthers
    case showInFinder

    /// - Parameter isFrontmost: The clicked app is the one in front.
    public static func route(modifiers: DockClickModifiers, isFrontmost: Bool) -> DockClickAction {
        switch (modifiers.contains(.option), modifiers.contains(.command)) {
        case (true, true): .hideOthers
        case (false, true): .showInFinder
        case (true, false): isFrontmost ? .hide : .openHidingFront
        case (false, false): .open
        }
    }
}

public extension DockLayout {
    /// Keeps an app in the Dock: it goes after the last app or folder, where the system Dock puts a new one.
    static func pinning(_ app: DockApp, in items: [DockItem]) -> [DockItem] {
        guard !app.isFinder, !items.contains(where: { $0.contains(app) }) else { return items }
        let lastApp = items.lastIndex { item in
            switch item {
            case .app, .folder: true
            case .widget, .stack: false
            }
        }
        var result = items
        result.insert(.app(app), at: lastApp.map { $0 + 1 } ?? 0)
        return result
    }
}

private extension DockItem {
    func contains(_ target: DockApp) -> Bool {
        let key = DockRunningApps.normalized(target.path)
        switch self {
        case let .app(app): return DockRunningApps.normalized(app.path) == key
        case let .folder(folder): return folder.apps.contains { DockRunningApps.normalized($0.path) == key }
        case .widget, .stack: return false
        }
    }
}
