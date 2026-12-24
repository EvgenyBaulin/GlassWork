import Foundation

/// Which files of a stack are selected, and what a drag out of it carries. Pure, so the rules are testable
/// without a window.
public struct DockFileSelection: Equatable, Sendable {
    public private(set) var selected: Set<String> = []
    private var anchor: String?

    public init(selected: Set<String> = []) {
        self.selected = selected
    }

    /// A click with the keys held. ⌘ toggles one file, ⇧ extends from the last file clicked. Returns true for a
    /// plain click, which opens the file and leaves the selection alone.
    public mutating func click(_ path: String, command: Bool, shift: Bool, order: [String]) -> Bool {
        if shift, let anchor, let start = order.firstIndex(of: anchor), let end = order.firstIndex(of: path) {
            let range = order[min(start, end) ... max(start, end)]
            selected = command ? selected.union(range) : Set(range)
            return false
        }
        if command || shift {
            if selected.contains(path) {
                selected.remove(path)
            } else {
                selected.insert(path)
            }
            anchor = path
            return false
        }
        return true
    }

    /// What a drag that starts on this file carries, in the order the files are on show. Grabbing a file outside
    /// the selection drags that file alone and makes it the selection.
    public mutating func grab(_ path: String, order: [String]) -> [String] {
        if !selected.contains(path) {
            selected = [path]
            anchor = path
        }
        return order.filter(selected.contains)
    }

    public mutating func clear() {
        selected = []
        anchor = nil
    }

    /// Files that left the stack no longer count.
    public mutating func keep(only order: [String]) {
        let present = Set(order)
        selected = selected.intersection(present)
        if let anchor, !present.contains(anchor) {
            self.anchor = nil
        }
    }
}

public enum DockFileDrag {
    /// The newest finished download, which the Downloads tile hands out. Files still arriving cannot be moved.
    public static func newestFinished(in files: [DockFile]) -> DockFile? {
        DockFiles.ordered(files, by: .dateAdded).first { !$0.isDownloading }
    }

    /// How far the pointer travels with the button down before a file leaves. Small, so a drag starts at once.
    public static let startDistance = 3.0
}

/// What happens to files dropped on a folder in the Dock.
public enum DockFileOperation: Sendable, Equatable {
    case move, copy
}

public enum DockFileDrop {
    /// ⌘ forces a move and ⌥ forces a copy; otherwise files move within a volume and copy between volumes.
    public static func operation(sameVolume: Bool, option: Bool, command: Bool) -> DockFileOperation {
        if command { return .move }
        if option { return .copy }
        return sameVolume ? .move : .copy
    }

    /// A name that is not taken, the way Finder makes one: "report copy.pdf", then "report copy 2.pdf".
    public static func uniqueName(_ name: String, isTaken: (String) -> Bool) -> String {
        guard isTaken(name) else { return name }
        let base = (name as NSString).deletingPathExtension
        let fileExtension = (name as NSString).pathExtension
        let suffix = fileExtension.isEmpty ? "" : ".\(fileExtension)"
        var candidate = "\(base) copy\(suffix)"
        var number = 2
        while isTaken(candidate) {
            candidate = "\(base) copy \(number)\(suffix)"
            number += 1
        }
        return candidate
    }

    /// Dropping a folder into itself or into one of its own subfolders would never end.
    public static func isInside(_ folder: String, of source: String) -> Bool {
        let source = source.hasSuffix("/") ? source : source + "/"
        let folder = folder.hasSuffix("/") ? folder : folder + "/"
        return folder.hasPrefix(source)
    }

    /// Moves or copies files into a folder, by the keys held at the drop, and says what did not make it.
    ///
    /// Blocks until the files are there, which can take minutes between volumes: never call it on the main thread.
    public static func transfer(
        _ urls: [URL], into folder: URL, option: Bool, command: Bool
    ) -> [DockFileDropFailure] {
        let manager = FileManager.default
        let targetVolume = volume(of: folder)
        var failures: [DockFileDropFailure] = []
        for url in urls {
            if url.deletingLastPathComponent().standardizedFileURL == folder.standardizedFileURL { continue }
            if isInside(folder.path, of: url.path) {
                failures.append(DockFileDropFailure(name: url.lastPathComponent, reason: .intoItself))
                continue
            }
            let operation = operation(sameVolume: volume(of: url) == targetVolume, option: option, command: command)
            let name = uniqueName(url.lastPathComponent) {
                manager.fileExists(atPath: folder.appending(path: $0).path)
            }
            let destination = folder.appending(path: name)
            do {
                switch operation {
                case .move: try manager.moveItem(at: url, to: destination)
                case .copy: try manager.copyItem(at: url, to: destination)
                }
            } catch {
                let reason = DockFileDropFailure.Reason.failed(error.localizedDescription)
                failures.append(DockFileDropFailure(name: url.lastPathComponent, reason: reason))
            }
        }
        return failures
    }

    private static func volume(of url: URL) -> AnyHashable? {
        (try? url.resourceValues(forKeys: [.volumeIdentifierKey]))?.volumeIdentifier as? AnyHashable
    }
}

/// A file a drop could not put into its folder.
public struct DockFileDropFailure: Sendable, Equatable {
    public enum Reason: Sendable, Equatable {
        case intoItself
        /// The system's own words for what went wrong.
        case failed(String)
    }

    public let name: String
    public let reason: Reason
}

/// Where a tile dragged along the bar lands, and when letting go outside takes it out of the Dock.
public enum DockBarDrop {
    public enum Target: Equatable, Sendable {
        /// Between tiles: the tile goes in front of the one at this index, or last when it is the count.
        case gap(Int)
        /// Over the middle of a tile: a folder is made, or the folder takes the app. `after` says which side of the
        /// middle the pointer is on, for when holding is not long enough and the tile only goes next to it.
        case onto(Int, after: Bool)
    }

    /// Past this distance from the bar, in points, letting go takes the item out of the Dock.
    public static let removeDistance = 60.0
    /// The middle of a tile, as a share of its size, where holding makes a folder.
    public static let centreShare = 0.5

    /// - Parameters:
    ///   - pointer: Along the bar, in the same frame as `centers`.
    ///   - centers: The middle of each tile, in order.
    ///   - size: The width of a tile.
    public static func target(pointer: Double, centers: [Double], size: Double) -> Target {
        for (index, center) in centers.enumerated() {
            if abs(pointer - center) <= size * centreShare / 2 {
                return .onto(index, after: pointer > center)
            }
            if pointer < center {
                return .gap(index)
            }
        }
        return .gap(centers.count)
    }

    /// True once the drop point is further from the bar than the threshold, on any side.
    public static func isOutside(_ point: CGPoint, bar: CGRect, distance: Double = removeDistance) -> Bool {
        !bar.insetBy(dx: -distance, dy: -distance).contains(point)
    }
}

public extension DockLayout {
    /// Moves a tile in front of another, or last. Only tiles of its own kind move among themselves, as the bar
    /// groups apps and folders, widgets and stacks.
    static func moving(_ item: DockItem, before target: DockItem?, in items: [DockItem]) -> [DockItem] {
        guard let from = items.firstIndex(of: item), item != target else { return items }
        var result = items
        result.remove(at: from)
        if let target, let index = result.firstIndex(of: target) {
            result.insert(item, at: index)
        } else {
            result.append(item)
        }
        return result
    }
}
