import Foundation

public extension DockApp {
    static let finder = DockApp(path: "/System/Library/CoreServices/Finder.app", name: "Finder")

    var isFinder: Bool {
        if Self.normalizedPath(path) == Self.finder.path { return true }
        // Keep ordinary symlink spellings, but an alias must not make Finder removable.
        let resolved = URL(fileURLWithPath: path).resolvingSymlinksInPath()
        return Self.normalizedPath(resolved.path(percentEncoded: false)) == Self.finder.path
    }

    /// Bundle URLs from the system Dock and running apps may end in a slash; presets usually do not.
    static func normalizedPath(_ path: String) -> String {
        let standardized = URL(fileURLWithPath: path).standardizedFileURL.path(percentEncoded: false)
        return standardized.count > 1 && standardized.hasSuffix("/")
            ? String(standardized.dropLast()) : standardized
    }
}

extension AppFolder {
    mutating func normalize() {
        apps = DockLayout.uniqueApps(apps)
        var counts: [String: Int] = [:]
        for (path, count) in launchCounts {
            // Sum because each key counts separate launches; Most Used must keep all of that history.
            counts[DockApp.normalizedPath(path), default: 0] += count
        }
        launchCounts = counts
    }
}

public extension DockLayout {
    /// Keeps the first name and position for each canonical app path, independently in each container.
    static func uniqueApps(_ apps: [DockApp]) -> [DockApp] {
        var seen = Set<String>()
        return apps.map { DockApp(path: $0.path, name: $0.name) }.filter { seen.insert($0.path).inserted }
    }
}

public extension DockSettings {
    /// Applies at load and at settings mutations, including hand edits, imports, undo and presets.
    mutating func normalize() {
        var seen = Set<String>()
        let savedFinder = apps.first(where: \.isFinder) ?? .finder
        let finder = DockApp(path: DockApp.finder.path, name: savedFinder.name)
        items = [.app(finder)] + items.compactMap { item in
            switch item {
            case let .app(app):
                let app = DockApp(path: app.path, name: app.name)
                return !app.isFinder && seen.insert(app.path).inserted ? .app(app) : nil
            case var .folder(folder):
                folder.normalize()
                folder.apps.removeAll(where: \.isFinder)
                return .folder(folder)
            case .widget, .stack:
                return item
            }
        }
        // Kept in the saved schema for older versions, but the Trash is now always present.
        showsTrash = true
        for index in presets.indices {
            for folder in presets[index].folders.indices {
                presets[index].folders[folder].normalize()
                presets[index].folders[folder].apps.removeAll(where: \.isFinder)
            }
        }
    }
}
