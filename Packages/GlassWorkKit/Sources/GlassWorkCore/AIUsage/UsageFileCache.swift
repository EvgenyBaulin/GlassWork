import Foundation
import Synchronization

struct UsageFile: Sendable, Equatable {
    let url: URL
    let size: Int
    let modifiedAt: Date

    init(url: URL, size: Int, modifiedAt: Date) {
        self.url = url
        self.size = size
        self.modifiedAt = modifiedAt
    }

    init?(url: URL) {
        // A URL returned by a directory listing can carry cached resource values.
        let fresh = URL(filePath: url.path)
        guard let values = try? fresh.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]),
              let size = values.fileSize, let modifiedAt = values.contentModificationDate else { return nil }
        self.init(url: url, size: size, modifiedAt: modifiedAt)
    }
}

/// Keeps parsed counters, including a successful read with no counters, never log contents.
final class UsageFileCache<Value: Sendable>: Sendable {
    struct Entry: Sendable {
        let file: UsageFile
        let value: Value?
    }

    private struct State: Sendable {
        var listed: [String: UsageFile] = [:]
        var entries: [String: Entry] = [:]
    }

    private let state = Mutex(State())

    var count: Int { state.withLock { $0.entries.count } }
    var isEmpty: Bool { state.withLock { $0.entries.isEmpty } }

    func retain(_ files: [UsageFile]) {
        state.withLock { state in
            state.listed = Dictionary(files.map { ($0.url.path, $0) }, uniquingKeysWith: { _, last in last })
            state.entries = state.entries.filter { state.listed[$0.key] == $0.value.file }
        }
    }

    func cached(_ file: UsageFile) -> Entry? {
        state.withLock { state in
            guard let entry = state.entries[file.url.path], entry.file == file else { return nil }
            return entry
        }
    }

    func store(_ value: Value?, for file: UsageFile) {
        state.withLock { state in
            // An overlapping older pass must not restore entries evicted by the latest listing.
            guard state.listed[file.url.path] == file else { return }
            state.entries[file.url.path] = Entry(file: file, value: value)
        }
    }
}
