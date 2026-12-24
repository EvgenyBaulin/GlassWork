import CoreGraphics
import Foundation

/// A window minimised out of sight, as the Dock shows it.
public struct DockMinimizedWindow: Equatable, Sendable, Identifiable {
    /// Ours, stable while the window stays minimised.
    public let id: Int
    public let pid: Int32
    public var app: DockApp
    /// Nil when the window has no title.
    public var title: String?
    /// Where it stood before it was minimised, in the window server's coordinates.
    public var frame: CGRect

    public init(id: Int, pid: Int32, app: DockApp, title: String? = nil, frame: CGRect = .zero) {
        self.id = id
        self.pid = pid
        self.app = app
        self.title = title
        self.frame = frame
    }

    /// What names the window: its title, or the app when it has none.
    public var name: String {
        title ?? app.name
    }
}

/// Every minimised window, in the order they were seen: a new one joins at the end, as in the system Dock.
public struct DockMinimizedList: Equatable, Sendable {
    public private(set) var windows: [DockMinimizedWindow] = []

    public init() {}

    /// What one app has minimised now. Nil means the app did not answer: what was known about it stays.
    public mutating func update(pid: Int32, windows found: [DockMinimizedWindow]?) {
        guard let found else { return }
        var fresh = found
        windows = windows.compactMap { known in
            guard known.pid == pid else { return known }
            guard let index = fresh.firstIndex(where: { $0.id == known.id }) else { return nil }
            return fresh.remove(at: index)
        }
        windows += fresh
    }

    /// The app quit.
    public mutating func remove(pid: Int32) {
        windows.removeAll { $0.pid == pid }
    }

    public mutating func removeAll() {
        windows = []
    }
}

/// When an app that did not answer a scan is asked again.
public enum DockScanRetry {
    private static let delays: [Duration] = [.seconds(2), .seconds(10), .seconds(30)]

    /// Nil after the last try: a hung app is not polled for ever, and its next notification starts over.
    public static func delay(afterTimeouts count: Int) -> Duration? {
        delays.indices.contains(count - 1) ? delays[count - 1] : nil
    }
}

/// Where minimised windows show: in their own section, or counted on the app's tile.
public struct DockMinimizedSection: Equatable, Sendable {
    public var section: [DockMinimizedWindow]
    /// By app path, for tiles that are on the bar.
    public var counts: [String: Int]

    /// - Parameter intoApp: The system's "Minimize windows into application icon" setting.
    /// - Parameter tiles: Paths of the apps with a tile of their own. A window of an app without one stays in the
    ///   section, so it can always be reached.
    public init(_ windows: [DockMinimizedWindow], intoApp: Bool, tiles: [String]) {
        guard intoApp else {
            section = windows
            counts = [:]
            return
        }
        let shown = Dictionary(tiles.map { (DockApp.normalizedPath($0), $0) }) { first, _ in first }
        var section: [DockMinimizedWindow] = []
        var counts: [String: Int] = [:]
        for window in windows {
            if let path = shown[DockApp.normalizedPath(window.app.path)] {
                counts[path, default: 0] += 1
            } else {
                section.append(window)
            }
        }
        self.section = section
        self.counts = counts
    }
}

/// The app did not answer in time.
public struct DockWindowTimeout: Error, Equatable {
    public init() {}
}

/// One app's windows, read through Accessibility. Every call may find the app hung.
public protocol DockWindowSource {
    associatedtype Window
    func windows() throws(DockWindowTimeout) -> [Window]
    func isMinimized(_ window: Window) throws(DockWindowTimeout) -> Bool
    func title(of window: Window) throws(DockWindowTimeout) -> String?
    func frame(of window: Window) throws(DockWindowTimeout) -> CGRect
}

public enum DockMinimizedScan {
    public struct Found<Window> {
        public let window: Window
        public let title: String?
        public let frame: CGRect
    }

    /// The app's minimised windows. Nil when it stopped answering: half a list would drop windows that are there.
    public static func read<Source: DockWindowSource>(_ source: Source) -> [Found<Source.Window>]? {
        do {
            var result: [Found<Source.Window>] = []
            for window in try source.windows() where try source.isMinimized(window) {
                let title = try source.title(of: window)?.trimmingCharacters(in: .whitespacesAndNewlines)
                try result.append(Found(
                    window: window,
                    title: title?.isEmpty == false ? title : nil,
                    frame: source.frame(of: window)
                ))
            }
            return result
        } catch {
            return nil
        }
    }
}

/// What the system Dock is set to do. GlassWork's Dock follows it: macOS itself performs the minimise animation.
public struct DockSystemOptions: Equatable, Sendable {
    public enum MinimizeEffect: String, Sendable {
        case genie, scale, suck
    }

    public var minimizesIntoApp = false
    public var effect = MinimizeEffect.genie
    public var animatesLaunches = true

    public init() {}

    /// What the system Dock is set to now.
    public static var current: DockSystemOptions {
        DockSystemOptions { CFPreferencesCopyAppValue($0 as CFString, "com.apple.dock" as CFString) }
    }

    /// - Parameter value: Reads a key of the system Dock's preferences; absent keys keep the macOS defaults.
    public init(_ value: (String) -> Any?) {
        minimizesIntoApp = value("minimize-to-application") as? Bool ?? false
        effect = (value("mineffect") as? String).flatMap(MinimizeEffect.init) ?? .genie
        animatesLaunches = value("launchanim") as? Bool ?? true
    }
}
